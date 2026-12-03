#include "recolor.glsl"

uniform sampler2D MagicCircle;
uniform sampler2D FireBeam;
uniform sampler2D RuneRing;
uniform sampler2D NoiseTile;

// Ray-horizontal-plane intersection at y = planeY. Returns t > 0 or -1.0 if missed.
float hitPlaneY(vec3 ro, vec3 rd, float planeY) {
    if (abs(rd.y) < 1e-4) return -1.0;
    float t = (planeY - ro.y) / rd.y;
    return t > 0.0 ? t : -1.0;
}

// Ray-arbitrary-plane intersection. Returns t > 0 or -1.0 if missed.
float hitPlane(vec3 ro, vec3 rd, vec3 p0, vec3 n) {
    float denom = dot(rd, n);
    if (abs(denom) < 1e-4) return -1.0;
    float t = dot(p0 - ro, n) / denom;
    return t > 0.0 ? t : -1.0;
}

// Closest distance from ray (ro, rd) to line segment (a -> b).
float raySegDist(vec3 ro, vec3 rd, vec3 a, vec3 b, out float tRay, out float tSeg) {
    vec3 u = rd;
    vec3 v = b - a;
    vec3 w = ro - a;
    float aDot = dot(u, u);
    float bDot = dot(u, v);
    float cDot = dot(v, v);
    float dDot = dot(u, w);
    float eDot = dot(v, w);
    float denom = aDot * cDot - bDot * bDot;
    float sc, tc;
    if (denom < 1e-5) {
        sc = 0.0;
        tc = (bDot > cDot ? dDot / bDot : eDot / cDot);
    } else {
        sc = (bDot * eDot - cDot * dDot) / denom;
        tc = (aDot * eDot - bDot * dDot) / denom;
    }
    sc = max(sc, 0.0);
    tc = clamp(tc, 0.0, 1.0);
    tRay = sc;
    tSeg = tc;
    vec3 pRay = ro + u * sc;
    vec3 pSeg = a + v * tc;
    return length(pRay - pSeg);
}

// Sample MagicCircle texture on 2D local plane p with radius R and rotation angle.
vec3 sampleMagicCircle(vec2 p, float R, float angle) {
    vec2 uv = (rot(angle) * p) / max(R * 2.0, 0.001) + 0.5;
    if (uv.x <= 0.0 || uv.x >= 1.0 || uv.y <= 0.0 || uv.y >= 1.0) {
        return vec3(0.0);
    }
    vec4 tex = texture(MagicCircle, uv);
    return tex.rgb * tex.a;
}

// Sample cylindrical RuneRing band around centerXZ at height [bandY - halfH, bandY + halfH].
vec3 sampleRuneBand(vec3 rd, float sceneT, vec2 centerXZ, float rad, float bandY, float halfH, float spinAngle) {
    vec2 d = rd.xz;
    vec2 oc = -centerXZ;
    float a = dot(d, d);
    if (a < 1e-6) return vec3(0.0);
    float b = dot(oc, d);
    float c = dot(oc, oc) - rad * rad;
    float disc = b * b - a * c;
    if (disc <= 0.0) return vec3(0.0);

    float sq = sqrt(disc);
    float t1 = (-b - sq) / a;
    float t2 = (-b + sq) / a;
    vec3 col = vec3(0.0);

    for (int i = 0; i < 2; i++) {
        float t = (i == 0) ? t1 : t2;
        if (t > 0.0 && t < sceneT) {
            vec3 hp = rd * t;
            float v = (hp.y - (bandY - halfH)) / max(halfH * 2.0, 0.001);
            if (v > 0.0 && v < 1.0) {
                vec2 rel = hp.xz - centerXZ;
                float ang = atan(rel.y, rel.x) + spinAngle;
                float u = fract(ang / TAU * 2.0);
                vec4 tex = texture(RuneRing, vec2(u, v));
                col += tex.rgb * tex.a * (i == 0 ? 1.0 : 0.65);
            }
        }
    }
    return col;
}

// Sample FireBeam texture mapped onto a vertical column around Target.
vec3 sampleFireBeamColumn(vec3 rd, float sceneT, vec2 centerXZ, float colR, float yMin, float yMax, float scrollY, float spin) {
    vec2 d = rd.xz;
    vec2 oc = -centerXZ;
    float a = dot(d, d);
    if (a < 1e-6) return vec3(0.0);
    float b = dot(oc, d);
    float c = dot(oc, oc) - colR * colR;
    float disc = b * b - a * c;
    if (disc <= 0.0) return vec3(0.0);

    float t = (-b - sqrt(disc)) / a;
    if (t <= 0.0 || t >= sceneT) return vec3(0.0);

    vec3 hp = rd * t;
    if (hp.y < yMin || hp.y > yMax) return vec3(0.0);

    vec2 rel = hp.xz - centerXZ;
    float ang = atan(rel.y, rel.x) + spin;
    float u = fract(ang / TAU * 2.0);
    float v = fract((hp.y - yMin) / max(colR * 4.0, 1.0) - scrollY);

    vec2 n = texture(NoiseTile, vec2(u * 1.5, v * 0.75 - scrollY * 0.3)).rg - 0.5;
    vec4 beam = texture(FireBeam, vec2(fract(u + n.x * 0.08), fract(v + n.y * 0.06)));
    return beam.rgb * beam.a;
}

// Quadratic Bezier point
vec3 bezier2(vec3 p0, vec3 p1, vec3 p2, float s) {
    vec3 a = mix(p0, p1, s);
    vec3 b = mix(p1, p2, s);
    return mix(a, b, s);
}

void main() {
    vec3 rd = viewDir(texCoord);
    vec3 scenePos = scenePosAt(texCoord);
    bool isSky = skyAt(texCoord);
    float sceneT = isSky ? FAR : length(scenePos);
    vec3 base = sampleScene(texCoord);

    float R = P0.x;
    float elapsed = P0.y;
    float chargeProg = P0.w;

    float detProg = P1.x;
    float flash = P1.y;
    float pillar = P1.z;
    float shockwaveR = P1.w;

    vec3 accent = recolor(P2.rgb);
    vec3 coreWhite = vec3(1.0, 0.96, 0.90);
    vec3 fireGold = mix(vec3(1.0, 0.72, 0.22), accent, 0.35);
    vec3 fireCrimson = mix(vec3(1.0, 0.16, 0.04), accent, 0.45);
    vec3 pureRedBeam = vec3(1.0, 0.10, 0.04);

    vec3 glow = vec3(0.0);

    // 1. Charge & Cosmic Mana Supply Phase (7-Tier Magic Circles + Purple Mana Planet + Curved Red Beams)
    if (chargeProg > 0.001 && detProg < 0.28) {
        float fadeOut = 1.0 - smoothstep(0.0, 0.28, detProg);
        float pinch = chargeProg > 0.90 ? (1.0 - (chargeProg - 0.90) / 0.10 * 0.65) : 1.0;

        // 1a. 7-Tier Magic Circles unfolding sequentially from bottom to top:
        // Bottom -> Top sizes: Medium, Small, Med-Large, Medium, Small, Large, Extra-Large
        float tierScales[7] = float[7](0.60, 0.36, 0.88, 0.58, 0.34, 1.12, 1.58);
        float tierHeights[7] = float[7](
            Target.y + 1.2,
            Target.y + 10.0 + R * 0.10,
            Target.y + 20.0 + R * 0.22,
            Target.y + 31.0 + R * 0.34,
            Target.y + 42.0 + R * 0.46,
            Target.y + 55.0 + R * 0.60,
            Target.y + 72.0 + R * 0.78
        );

        for (int i = 0; i < 7; i++) {
            float startT = float(i) * 0.075;
            float localProg = saturate((chargeProg - startT) / 0.16);
            if (localProg > 0.001) {
                float openScale = mix(0.25, 1.0, smoothstep(0.0, 1.0, localProg));
                float tPlane = hitPlaneY(vec3(0.0), rd, tierHeights[i]);
                if (tPlane > 0.0 && tPlane < sceneT) {
                    vec3 hp = rd * tPlane;
                    float dir = (i % 2 == 0) ? 1.0 : -1.0;
                    float spin = elapsed * (0.42 + float(i) * 0.07) * dir;
                    float rad = R * tierScales[i] * openScale * pinch;
                    vec3 mc = sampleMagicCircle(hp.xz - Target.xz, rad, spin);
                    float boost = (i == 6) ? 1.55 : 1.15;
                    glow += recolor(mc) * localProg * fadeOut * boost;
                }
            }
        }

        // Rotating Rune Cylinder wrapping the middle tiers
        float runeProg = saturate((chargeProg - 0.18) / 0.25);
        if (runeProg > 0.001) {
            vec3 runeBand = sampleRuneBand(rd, sceneT, Target.xz, R * 0.82 * pinch, Target.y + 22.0 + R * 0.24, 4.5 + R * 0.08, -elapsed * 0.8);
            glow += recolor(runeBand) * runeProg * fadeOut * 1.25;
        }

        // 1b. Cosmic Purple Mana Planet & Red Extra-Large Ring in High Sky
        float cosmicProg = saturate((chargeProg - 0.22) / 0.25);
        if (cosmicProg > 0.001) {
            vec3 planetCenter = Target + vec3(R * 0.38, 148.0 + R * 1.85, -R * 0.32);
            float planetR = (24.0 + R * 0.42) * smoothstep(0.0, 1.0, cosmicProg);
            vec3 ringN = normalize(vec3(0.28, 0.92, -0.24));
            vec3 ringU = normalize(cross(vec3(0.0, 0.0, 1.0), ringN));
            vec3 ringV = cross(ringN, ringU);

            // Ray-sphere intersection for the purple mana planet
            vec3 ocP = -planetCenter;
            float bP = dot(ocP, rd);
            float cP = dot(ocP, ocP) - planetR * planetR;
            float discP = bP * bP - cP;
            float tPlanet = FAR;
            bool hitPlanet = false;
            if (discP > 0.0) {
                float tp = -bP - sqrt(discP);
                if (tp > 0.0 && tp < sceneT) {
                    tPlanet = tp;
                    hitPlanet = true;
                }
            }

            // Ray-plane intersection for the single Red Extra-Large Ring around the planet
            float tRing = hitPlane(vec3(0.0), rd, planetCenter, ringN);
            vec3 ringGlow = vec3(0.0);
            if (tRing > 0.0 && tRing < sceneT) {
                vec3 rp = rd * tRing - planetCenter;
                vec2 local2D = vec2(dot(rp, ringU), dot(rp, ringV));
                float ringR = planetR * 2.55;
                float distFromCenter = length(local2D);
                // Keep outer planetary ring clear of the planet core & occlude back half behind planet
                if (distFromCenter > planetR * 1.08 && (!hitPlanet || tRing < tPlanet)) {
                    vec3 mcRing = sampleMagicCircle(local2D, ringR, elapsed * 0.35);
                    float lumRing = max(mcRing.r, max(mcRing.g, mcRing.b));
                    ringGlow = mix(pureRedBeam, vec3(1.0, 0.45, 0.20), saturate(lumRing * 0.6)) * lumRing * 2.1 * cosmicProg * fadeOut;
                }
            }

            if (hitPlanet) {
                vec3 hp = rd * tPlanet;
                vec3 nrm = normalize(hp - planetCenter);
                float fresnel = pow(1.0 - saturate(dot(nrm, -rd)), 2.5);
                vec2 sphereUV = vec2(atan(nrm.z, nrm.x) / TAU + 0.5 + elapsed * 0.03, acos(clamp(nrm.y, -1.0, 1.0)) / PI);
                float swirl = texture(NoiseTile, fract(sphereUV * 2.0)).r;
                float pulse = 0.75 + 0.25 * sin(elapsed * 4.5 + swirl * 6.0);

                vec3 deepPurple = vec3(0.24, 0.04, 0.48);
                vec3 brightViolet = vec3(0.75, 0.25, 1.0);
                vec3 planetCol = mix(deepPurple, brightViolet, swirl * 0.85) * pulse + vec3(0.9, 0.45, 1.0) * fresnel * 1.4;
                base = mix(base, planetCol, cosmicProg * fadeOut * 0.96);
                glow += vec3(0.65, 0.18, 1.0) * fresnel * 0.9 * cosmicProg * fadeOut;
            } else {
                // Soft purple atmospheric halo around planet
                float bClosest = max(0.0, -bP);
                if (bClosest < sceneT) {
                    float dPerp = length(rd * bClosest - planetCenter);
                    float halo = exp(-max(dPerp - planetR, 0.0) / max(planetR * 0.45, 1.0)) * 0.48;
                    glow += vec3(0.58, 0.14, 0.95) * halo * cosmicProg * fadeOut;
                }
            }

            glow += ringGlow;

            // 1c. Curved Red Energy Beams arcing from surroundings & planet into the 7-tier circles
            float beamPhase = saturate((chargeProg - 0.34) / 0.64);
            if (beamPhase > 0.001) {
                for (int k = 0; k < 8; k++) {
                    float ang = float(k) * TAU / 8.0 + elapsed * 0.18;
                    float spread = R * 1.85 + 24.0;
                    // Alternate origins: around the planet and wide outer sky perimeter
                    vec3 p0 = (k % 2 == 0)
                        ? planetCenter + vec3(cos(ang) * planetR * 1.4, -planetR * 0.3, sin(ang) * planetR * 1.4)
                        : Target + vec3(cos(ang) * spread, 95.0 + R * 1.2 + sin(float(k) * 1.7) * 18.0, sin(ang) * spread);

                    // Outward sweeping control point so the beam curves dramatically before diving into the circles
                    vec3 p1 = Target + vec3(cos(ang + 0.65) * (spread * 1.15), 55.0 + R * 0.85, sin(ang + 0.65) * (spread * 1.15));
                    // Target different tiers of the 7-tier stack
                    float targetY = tierHeights[k % 7];
                    vec3 p2 = vec3(Target.x + cos(ang + 1.1) * (R * 0.25), targetY, Target.z + sin(ang + 1.1) * (R * 0.25));

                    vec3 prevPt = p0;
                    float travelMax = smoothstep(0.0, 0.72, beamPhase);
                    for (int seg = 1; seg <= 6; seg++) {
                        float s1 = float(seg) / 6.0;
                        if (s1 > travelMax + 0.16) break;
                        vec3 nextPt = bezier2(p0, p1, p2, s1);
                        float tRay, tSeg;
                        float dBeam = raySegDist(vec3(0.0), rd, prevPt, nextPt, tRay, tSeg);
                        if (tRay < sceneT) {
                            float segFade = saturate((travelMax - (s1 - 0.16)) / 0.16);
                            float pulseAlong = 0.65 + 0.35 * sin((s1 - elapsed * 2.2) * 12.0);
                            float w = (0.45 + R * 0.015) * (0.7 + 0.5 * beamPhase);
                            float bCore = exp(-dBeam / max(w, 0.15)) * 1.1 * segFade * pulseAlong;
                            float bGlow = exp(-dBeam / max(w * 3.5, 0.6)) * 0.45 * segFade;
                            glow += (pureRedBeam * (bCore + bGlow) + coreWhite * saturate(bCore - 0.55) * 0.75) * fadeOut;
                        }
                        prevPt = nextPt;
                    }
                }
            }
        }

        // 1d. Central Vertical Convergence Beam piercing all 7 tiers
        float tCB, tSegCB;
        float topH = 72.0 + R * 0.78;
        float dCB = raySegDist(vec3(0.0), rd, Target, Target + vec3(0.0, topH, 0.0), tCB, tSegCB);
        if (tCB < sceneT) {
            float beamW = mix(1.8, 0.35, chargeProg) + 0.18 * sin(elapsed * 20.0);
            float bCore = exp(-dCB / max(beamW, 0.1)) * (0.3 + 1.8 * chargeProg * chargeProg);
            glow += mix(fireCrimson, coreWhite, saturate(bCore * 0.5)) * bCore * fadeOut;
        }
    }

    // 2. Detonation Phase: Spiraling Fire Pillar, Shockwave Ring & Mushroom Cloud
    if (detProg > 0.0001) {
        float fade = 1.0 - smoothstep(0.65, 1.0, detProg);

        // 2a. Towering Fire Pillar (Volumetric core + spiraling FireBeam shell)
        if (pillar > 0.005) {
            float tPillar, tSegP;
            float pHeight = 95.0 + R * 1.8;
            float dPillar = raySegDist(vec3(0.0), rd, Target - vec3(0.0, 12.0, 0.0), Target + vec3(0.0, pHeight, 0.0), tPillar, tSegP);
            if (tPillar < sceneT) {
                vec3 pHit = rd * tPillar;
                float hNorm = saturate((pHit.y - Target.y) / pHeight);
                float baseW = R * (0.26 + 0.18 * hNorm * hNorm) * (0.65 + 0.35 * pillar);
                float turb = fbm3(pHit * 0.08 - vec3(0.0, elapsed * 3.5, 0.0));
                float effD = dPillar - (turb - 0.5) * baseW * 0.65;

                float core = exp(-max(effD, 0.0) / max(baseW * 0.35, 0.5)) * 1.85;
                float outer = exp(-max(effD, 0.0) / max(baseW * 1.15, 1.5)) * 0.85;
                vec3 pCol = mix(fireCrimson, fireGold, saturate(core * 0.6)) + coreWhite * saturate(core - 0.85) * 0.7;
                glow += pCol * (core + outer) * pillar;
            }

            vec3 spiralFire = sampleFireBeamColumn(rd, sceneT, Target.xz, R * 0.32 * (0.7 + 0.3 * pillar), Target.y - 6.0, Target.y + pHeight, elapsed * 1.8, elapsed * 1.5);
            glow += recolor(spiralFire) * pillar * 1.35;
        }

        // 2b. Expanding Ground Shockwave Ring
        if (shockwaveR > 0.5) {
            float swFade = (1.0 - smoothstep(0.0, 0.55, detProg)) * fade;
            float tSw = hitPlaneY(vec3(0.0), rd, Target.y + 1.2);
            if (tSw > 0.0 && tSw < sceneT && swFade > 0.001) {
                vec3 hp = rd * tSw;
                float dist = length(hp.xz - Target.xz);
                float ringThick = max(2.0, R * 0.12);
                float ring = exp(-abs(dist - shockwaveR) / ringThick);
                float innerGlow = exp(-max(shockwaveR - dist, 0.0) / max(R * 0.35, 3.0)) * 0.35;
                glow += mix(fireCrimson, coreWhite, ring * 0.7) * (ring * 1.5 + innerGlow) * swFade;
            }
        }

        // 2c. Volumetric Mushroom Cloud Cap
        float capRise = Target.y + 22.0 + R * (0.55 + 0.65 * (1.0 - exp(-detProg * 3.5)));
        vec3 capCenter = vec3(Target.x, capRise, Target.z);
        float capR = R * (0.45 + 0.55 * (1.0 - exp(-detProg * 2.8)));
        vec3 oc = -capCenter;
        float bProj = dot(oc, rd);
        float cDist = dot(oc, oc) - (capR * 1.45) * (capR * 1.45);
        float disc = bProj * bProj - cDist;
        if (disc > 0.0) {
            float tNear = max(0.0, -bProj - sqrt(disc));
            float tFar = min(sceneT, -bProj + sqrt(disc));
            if (tFar > tNear) {
                float stepLen = (tFar - tNear) / 6.0;
                vec3 accum = vec3(0.0);
                float trans = 1.0;
                for (int i = 0; i < 6; i++) {
                    float tm = tNear + (float(i) + 0.5) * stepLen;
                    vec3 pos = rd * tm;
                    vec3 q = pos - capCenter;
                    q.y *= 1.55;
                    float dCap = length(q) / max(capR, 1.0);
                    float nTex = texture(NoiseTile, fract(pos.xz * 0.015 + vec2(elapsed * 0.05, -elapsed * 0.03))).r;
                    float n = mix(fbm3(pos * 0.065 - vec3(0.0, elapsed * 1.2, 0.0)), nTex, 0.45);
                    float density = saturate(1.15 - dCap + (n - 0.5) * 0.75);
                    if (density > 0.02) {
                        float heat = saturate((1.0 - detProg * 1.15) * (0.5 + n * 0.8));
                        vec3 smokeCol = vec3(0.08, 0.06, 0.07);
                        vec3 emberCol = mix(fireCrimson, fireGold, heat);
                        vec3 sampleCol = mix(smokeCol, emberCol, heat * density);
                        float alpha = density * 0.34 * fade;
                        accum += trans * sampleCol * alpha * 1.6;
                        trans *= (1.0 - alpha);
                    }
                }
                base = base * trans + accum;
            }
        }
    }

    vec3 col = base + glow;
    col = mix(col, coreWhite, saturate(flash * 0.78));

    fragColor = vec4(col, 1.0);
}
