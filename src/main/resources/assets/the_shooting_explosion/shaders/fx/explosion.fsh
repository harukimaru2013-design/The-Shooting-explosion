#include "recolor.glsl"

uniform sampler2D MagicCircle;
uniform sampler2D FireBeam;
uniform sampler2D RuneRing;
uniform sampler2D NoiseTile;
uniform sampler2D MilkyWay;
uniform vec3 PlanetPos;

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

// 2D distance from point p to segment (a -> b)
float sdSegment2D(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
    return length(pa - ba * h);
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

// Magic World's Space backdrop: surreal violet & crimson-magenta nebula + twinkling stars
vec3 sampleMagicSpaceBackdrop(vec3 rd, float t) {
    vec2 mwUV = vec2(atan(rd.z, rd.x) / TAU + 0.5 + t * 0.002, acos(clamp(rd.y, -1.0, 1.0)) / PI);
    vec3 mwTex = texture(MilkyWay, fract(mwUV)).rgb;

    float neb1 = fbm3(rd * 2.4 + vec3(0.0, t * 0.02, 0.0));
    float neb2 = fbm3(rd * 4.8 - vec3(t * 0.015, 0.0, 2.1));
    vec3 col = vec3(0.024, 0.004, 0.044) + mwTex * vec3(1.15, 0.42, 1.35) * 0.95;
    col += vec3(0.24, 0.03, 0.42) * smoothstep(0.32, 0.85, neb1) * 0.85;
    col += vec3(0.55, 0.08, 0.35) * smoothstep(0.48, 0.92, neb1 * neb2 * 1.6) * 0.55;

    // 3-layer twinkling stars
    float pix = 2.0 / max(OutSize.y, 1.0);
    for (int layer = 0; layer < 3; layer++) {
        float fl = float(layer);
        float scale = layer == 0 ? 95.0 : (layer == 1 ? 210.0 : 420.0);
        vec3 id = floor(rd * scale);
        float h = hash13(id + fl * 19.3);
        float threshold = layer == 0 ? 0.045 : 0.028;
        if (h <= threshold) {
            vec3 sd = normalize(id + 0.2 + 0.6 * vec3(hash13(id + 3.1), hash13(id + 7.7), hash13(id + 11.3)));
            float angDist = length(rd - sd);
            float sz = layer == 0 ? 1.25 : 0.85;
            float mag = pow(hash13(id + 5.9), 4.0) * (layer == 0 ? 6.5 : 2.2) + 0.25;
            float twinkle = 0.78 + 0.22 * sin(t * (2.2 + h * 35.0) + h * 97.0);
            vec3 tint = mix(vec3(0.72, 0.82, 1.0), vec3(1.0, 0.78, 0.92), hash13(id + 2.3));
            col += tint * mag * twinkle * exp(-sqr(angDist / (pix * sz))) * 0.55;
        }
    }

    return col;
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

// 4-pointed astroid star (circle divided in 4 with arcs inverted inward: ✦), ~1.0 block diameter
vec3 sampleManaSparkles(vec3 rd, float sceneT, vec3 center, float spreadXZ, float heightMin, float heightMax, float elapsed, float seedOffset, float intensity) {
    if (intensity <= 0.001) return vec3(0.0);
    vec3 upRef = abs(rd.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
    vec3 camR = normalize(cross(upRef, rd));
    vec3 camU = cross(rd, camR);

    vec3 col = vec3(0.0);
    for (int i = 0; i < 42; i++) {
        float fi = float(i) + seedOffset;
        float h1 = hash11(fi * 13.7);
        float h2 = hash11(fi * 29.3);
        float h3 = hash11(fi * 47.1);

        float ang = h1 * TAU + elapsed * (0.25 + h2 * 0.35) * (i % 2 == 0 ? 1.0 : -1.0);
        float rad = (0.18 + 0.82 * sqrt(h2)) * spreadXZ;
        float py = mix(heightMin, heightMax, fract(h3 + elapsed * (0.04 + 0.05 * h1)));
        vec3 p = center + vec3(cos(ang) * rad, py, sin(ang) * rad);

        float t = dot(p, rd);
        if (t <= 0.3 || t >= sceneT) continue;

        vec3 perp = rd * t - p;
        // ~1.0 block diameter (half-size ~0.50)
        float sz = max(0.48, t * 0.0028) * (0.80 + 0.40 * h3);
        float bound = sz * 2.2;
        if (dot(perp, perp) > bound * bound) continue;

        vec2 local = vec2(dot(perp, camR), dot(perp, camU));
        local = rot(elapsed * 1.6 + h1 * TAU) * local;
        vec2 q = abs(local) / sz;

        // Inverted 4-arc astroid shape: x^(2/3) + y^(2/3) <= 1 (exact 4-cusp concave star)
        float astroid = pow(max(q.x, 1e-4), 0.62) + pow(max(q.y, 1e-4), 0.62);
        float shape = 1.0 - smoothstep(0.78, 1.05, astroid);
        float halo = exp(-astroid * 2.2) * 0.45;
        float twinkle = 0.55 + 0.45 * sin(elapsed * (5.0 + h2 * 6.0) + h1 * 40.0);

        // Rainbow iridescent mana color
        vec3 rainbow = 0.55 + 0.45 * cos(TAU * (h1 + elapsed * 0.38) + vec3(0.0, 2.094, 4.188));
        vec3 pCol = mix(rainbow, vec3(1.0), shape * 0.55);
        col += pCol * (shape * 1.45 + halo) * twinkle;
    }
    return col * intensity;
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

    float spaceBlend = P3.x;
    float otherWorldBlend = P3.y;
    float galaxyExit = P3.z;
    float solarVis = P3.w;

    vec3 earthPos = Facing;
    vec3 gatePos = Origin;

    vec3 accent = recolor(P2.rgb);
    vec3 coreWhite = vec3(1.0, 0.96, 0.90);
    vec3 fireGold = mix(vec3(1.0, 0.72, 0.22), accent, 0.35);
    vec3 fireCrimson = mix(vec3(1.0, 0.16, 0.04), accent, 0.45);
    vec3 pureRedBeam = vec3(1.0, 0.10, 0.04);

    // Pitch-black darkening of the surrounding world during cast & charge
    float darkness = smoothstep(0.01, 0.05, chargeProg) * (1.0 - smoothstep(0.0, 0.12, detProg));
    base *= mix(1.0, 0.008, darkness);

    // Seamless portal teleport into Magic World's Space (no Earth/Solar/MilkyWay escape animation)
    if (otherWorldBlend > 0.001) {
        vec3 magicSpace = sampleMagicSpaceBackdrop(rd, elapsed);
        base = mix(base, magicSpace, otherWorldBlend);
        sceneT = mix(sceneT, FAR, smoothstep(0.15, 0.85, otherWorldBlend));
    }

    vec3 glow = vec3(0.0);

    // 1. Charge & Cosmic Mana Supply Phase (12.0s total)
    if (chargeProg > 0.001 && detProg < 0.28) {
        float fadeOut = 1.0 - smoothstep(0.0, 0.28, detProg);
        float pinch = chargeProg > 0.94 ? (1.0 - (chargeProg - 0.94) / 0.06 * 0.65) : 1.0;

        // 1a-0. Caster's 1.5-block Foot Magic Circle (unfolds first! 0.0s - 1.0s)
        float footProg = saturate(chargeProg / 0.08);
        if (footProg > 0.001) {
            float tFoot = hitPlaneY(vec3(0.0), rd, Caster.y + 0.08);
            if (tFoot > 0.0 && tFoot < sceneT) {
                vec3 hpF = rd * tFoot;
                float openFoot = mix(0.20, 1.0, smoothstep(0.0, 1.0, footProg));
                vec3 mcFoot = sampleMagicCircle(hpF.xz - Caster.xz, 1.5 * openFoot * pinch, elapsed * 0.65);
                glow += recolor(mcFoot) * footProg * fadeOut * 1.45;
            }
        }

        // 1a. 7-Tier Magic Circles unfolding sequentially after the foot circle (0.8s - 3.4s)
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
            float startT = 0.065 + float(i) * 0.026;
            float localProg = saturate((chargeProg - startT) / 0.065);
            if (localProg > 0.001 && otherWorldBlend < 0.99) {
                float openScale = mix(0.25, 1.0, smoothstep(0.0, 1.0, localProg));
                float tPlane = hitPlaneY(vec3(0.0), rd, tierHeights[i]);
                if (tPlane > 0.0 && tPlane < sceneT) {
                    vec3 hp = rd * tPlane;
                    float dir = (i % 2 == 0) ? 1.0 : -1.0;
                    float spin = elapsed * (0.42 + float(i) * 0.07) * dir;
                    float rad = R * tierScales[i] * openScale * pinch;
                    vec3 mc = sampleMagicCircle(hp.xz - Target.xz, rad, spin);
                    float boost = (i == 6) ? 1.55 : 1.15;
                    glow += recolor(mc) * localProg * fadeOut * boost * (1.0 - otherWorldBlend);
                }
            }
        }

        // Rotating Rune Cylinder wrapping the middle tiers
        float runeProg = saturate((chargeProg - 0.12) / 0.10);
        if (runeProg > 0.001 && otherWorldBlend < 0.99) {
            vec3 runeBand = sampleRuneBand(rd, sceneT, Target.xz, R * 0.82 * pinch, Target.y + 22.0 + R * 0.24, 4.5 + R * 0.08, -elapsed * 0.8);
            glow += recolor(runeBand) * runeProg * fadeOut * 1.25 * (1.0 - otherWorldBlend);
        }

        // 1b. White Magic Circle Gate right in front of the camera (100 blocks above tier 7, same top-down orientation):
        // 6 white magic circles appear ONE BY ONE (0.300..0.375)
        // -> 6 white lines draw sequentially to form a Hexagram (0.378..0.485)
        // -> When complete, the Hexagram flashes bright pure white (0.485..0.530)
        // -> THEN the Gate opens (0.530..0.568) revealing Magic World's Space inside BEFORE the camera passes through!
        float gateAppear = saturate((chargeProg - 0.295) / 0.015);
        float circleSeq = saturate((chargeProg - 0.300) / 0.075);
        float hexDraw = saturate((chargeProg - 0.378) / 0.107);
        float hexFlashPhase = saturate((chargeProg - 0.485) / 0.045);
        float hexCompleteFlash = (chargeProg >= 0.485 && chargeProg <= 0.530) ? sin(hexFlashPhase * PI) : 0.0;
        float gateOpen = saturate((chargeProg - 0.530) / 0.038);
        float gateFade = 1.0 - smoothstep(0.62, 0.68, chargeProg);
        if (gateAppear > 0.001 && gateFade > 0.001) {
            vec3 gateN = normalize(Facing);
            vec3 gateU = normalize(cross(abs(gateN.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0), gateN));
            vec3 gateV = cross(gateN, gateU);
            float gateR = 14.5 + R * 0.22;

            float tGate = hitPlane(vec3(0.0), rd, gatePos, gateN);
            if (tGate > 0.0 && tGate < sceneT) {
                vec3 gp = rd * tGate - gatePos;
                vec2 gLocal = vec2(dot(gp, gateU), dot(gp, gateV));
                float gDist = length(gLocal);
                if (gDist < gateR * 1.45) {
                    float hexR = gateR * 0.84;
                    float subR = gateR * 0.28;
                    float baseAng = elapsed * 0.28 + PI * 0.5;

                    vec2 cPos[6];
                    float circleFlash[6];
                    for (int i = 0; i < 6; i++) {
                        float ang = baseAng + float(i) * (TAU / 6.0);
                        cPos[i] = vec2(cos(ang), sin(ang)) * hexR;
                        circleFlash[i] = hexCompleteFlash * 2.2;
                    }

                    // Portal window: AFTER the Hexagram flashes white, the center opens to reveal Magic World's Space!
                    if (gateOpen > 0.01 && otherWorldBlend < 0.99 && gDist < hexR * 0.96) {
                        float portalMask = (1.0 - smoothstep(hexR * 0.68, hexR * 0.95, gDist)) * gateOpen;
                        vec3 peekSpace = sampleMagicSpaceBackdrop(rd, elapsed);
                        base = mix(base, peekSpace, portalMask * (1.0 - otherWorldBlend));
                    }

                    // Sequential 6-line Hexagram (六芒星) drawing & per-circle arrival flash
                    float hexLineGlow = 0.0;
                    float tipGlow = 0.0;
                    int edgeA[6] = int[6](0, 2, 4, 1, 3, 5);
                    int edgeB[6] = int[6](2, 4, 0, 3, 5, 1);

                    if (hexDraw > 0.0001) {
                        for (int e = 0; e < 6; e++) {
                            float stepVal = hexDraw * 6.0 - float(e);
                            if (stepVal > 0.0) {
                                float eProg = saturate(stepVal);
                                vec2 pA = cPos[edgeA[e]];
                                vec2 pB = cPos[edgeB[e]];
                                vec2 pCur = mix(pA, pB, eProg);

                                float dSeg = sdSegment2D(gLocal, pA, pCur);
                                float lw = max(gateR * 0.016, 0.22) * (1.0 + hexCompleteFlash * 1.4);
                                hexLineGlow += (exp(-dSeg / lw) * 1.45 + exp(-dSeg / (lw * 3.5)) * 0.35) * (1.0 + hexCompleteFlash * 2.8);

                                if (eProg < 0.999) {
                                    float dTip = length(gLocal - pCur);
                                    tipGlow += exp(-dTip / max(gateR * 0.048, 0.45)) * 2.4;
                                } else {
                                    float sinceHit = stepVal - 1.0;
                                    circleFlash[edgeB[e]] += exp(-sinceHit * 8.5) * 3.5;
                                }
                            }
                        }
                    }

                    // Render the 6 white magic circles at the hexagram vertices
                    float circlesGlow = 0.0;
                    float circlesHalo = 0.0;
                    for (int i = 0; i < 6; i++) {
                        float cStep = circleSeq * 6.0 - float(i);
                        if (cStep <= 0.0) {
                            continue;
                        }
                        float cProg = smoothstep(0.0, 1.0, saturate(cStep));
                        float curSubR = subR * mix(0.35, 1.0, cProg);
                        vec2 dLocal = gLocal - cPos[i];
                        float dSub = length(dLocal);
                        if (dSub < curSubR * 1.15) {
                            vec3 mcSub = sampleMagicCircle(dLocal, curSubR, elapsed * 0.45 + float(i) * (PI / 3.0));
                            float lumSub = max(mcSub.r, max(mcSub.g, mcSub.b));
                            float flashVal = circleFlash[i];
                            float circleBoost = (1.0 + flashVal + gateOpen * 0.7) * cProg;
                            circlesGlow += lumSub * 2.3 * circleBoost;
                            if (flashVal > 0.01) {
                                circlesHalo += flashVal * (exp(-sqr(dSub / max(curSubR * 0.85, 0.4))) * 0.95
                                                         + exp(-abs(dSub - curSubR * 0.88) / max(curSubR * 0.14, 0.3)) * 0.85);
                            }
                        }
                    }

                    // Portal ring & center white flash when Hexagram completes
                    float flashDisk = exp(-sqr(gDist / max(gateR * 0.72, 0.6))) * 2.6 * hexCompleteFlash;
                    float portalDisk = exp(-sqr(gDist / max(gateR * 0.56, 0.5))) * 0.85 * gateOpen * (1.0 - otherWorldBlend * 0.6);
                    float portalRing = exp(-abs(gDist - hexR) / max(gateR * 0.065, 0.4)) * (0.25 + 0.95 * gateOpen + 1.8 * hexCompleteFlash);

                    vec3 pureWhiteGate = vec3(1.0, 0.99, 0.98) * (circlesGlow + portalRing + hexLineGlow * 1.4 + tipGlow + flashDisk)
                                       + vec3(0.84, 0.94, 1.0) * (portalDisk + circlesHalo);
                    glow += pureWhiteGate * gateAppear * gateFade * fadeOut;
                }
            }
        }

        // 1c. Magic World's Space — Purple Mana Planet & Red Extra-Large Ring (aligned horizontally)
        float cosmicProg = saturate((chargeProg - 0.58) / 0.07);
        if (cosmicProg > 0.001 && otherWorldBlend > 0.005) {
            vec3 planetCenter = PlanetPos;
            float planetR = (42.0 + R * 0.58) * smoothstep(0.0, 1.0, cosmicProg);
            vec3 ringN = normalize(vec3(0.04, 0.998, -0.04));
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
                if (distFromCenter > planetR * 1.08 && (!hitPlanet || tRing < tPlanet)) {
                    vec3 mcRing = sampleMagicCircle(local2D, ringR, elapsed * 0.35);
                    float lumRing = max(mcRing.r, max(mcRing.g, mcRing.b));
                    ringGlow = mix(pureRedBeam, vec3(1.0, 0.45, 0.20), saturate(lumRing * 0.6)) * lumRing * 2.2 * cosmicProg * fadeOut;
                }
            }

            if (hitPlanet) {
                vec3 hp = rd * tPlanet;
                vec3 nrm = normalize(hp - planetCenter);
                float fresnel = pow(1.0 - saturate(dot(nrm, -rd)), 2.4);
                vec2 sphereUV = vec2(atan(nrm.z, nrm.x) / TAU + 0.5 + elapsed * 0.03, acos(clamp(nrm.y, -1.0, 1.0)) / PI);
                float swirl = texture(NoiseTile, fract(sphereUV * 2.2)).r;
                float veins = fbm3(nrm * 3.8 + vec3(elapsed * 0.18, -elapsed * 0.12, 0.0));
                float pulse = 0.78 + 0.22 * sin(elapsed * 4.5 + swirl * 6.0);

                vec3 deepPurple = vec3(0.18, 0.02, 0.42);
                vec3 brightViolet = vec3(0.78, 0.24, 1.0);
                vec3 plasmaMagenta = vec3(1.0, 0.42, 0.95);
                vec3 planetCol = mix(deepPurple, brightViolet, saturate(swirl * 0.7 + veins * 0.45)) * pulse;
                planetCol += plasmaMagenta * smoothstep(0.62, 0.88, veins) * 0.85;
                planetCol += vec3(0.92, 0.48, 1.0) * fresnel * 1.55;
                base = mix(base, planetCol, cosmicProg * fadeOut * 0.98);
                glow += vec3(0.68, 0.20, 1.0) * fresnel * 0.95 * cosmicProg * fadeOut;
            } else {
                float bClosest = max(0.0, -bP);
                if (bClosest < sceneT) {
                    float dPerp = length(rd * bClosest - planetCenter);
                    float halo = exp(-max(dPerp - planetR, 0.0) / max(planetR * 0.50, 1.0)) * 0.55;
                    glow += vec3(0.62, 0.16, 1.0) * halo * cosmicProg * fadeOut;
                }
            }

            glow += ringGlow;

            // Focal point right in front of the planet along Facing (viewDir) where thick mana gathers & compresses
            vec3 focalDir = normalize(Facing);
            vec3 focalPoint = planetCenter + focalDir * (planetR * 1.65);

            // 1c-1. Thick Outer Mana Gathering Streams converging into focalPoint + Compression Sphere
            float gatherPhase = saturate((chargeProg - 0.66) / 0.13);
            float compressPhase = saturate((chargeProg - 0.79) / 0.07);
            if (gatherPhase > 0.001) {
                for (int k = 0; k < 8; k++) {
                    float ang = float(k) * TAU / 8.0 + elapsed * 0.35;
                    float outerR = planetR * 3.8 + R * 0.8;
                    vec3 g0 = planetCenter + vec3(cos(ang) * outerR, planetR * (0.65 * sin(float(k) * 1.7) - 0.25), sin(ang) * outerR);
                    vec3 g1 = planetCenter + vec3(cos(ang + 0.85) * (outerR * 0.55), -planetR * 0.85, sin(ang + 0.85) * (outerR * 0.55));
                    vec3 g2 = focalPoint;

                    vec3 prevG = g0;
                    float gTravel = smoothstep(0.0, 0.88, gatherPhase);
                    for (int seg = 1; seg <= 6; seg++) {
                        float s1 = float(seg) / 6.0;
                        if (s1 > gTravel + 0.16) break;
                        vec3 nextG = bezier2(g0, g1, g2, s1);
                        float tRay, tSeg;
                        float dG = raySegDist(vec3(0.0), rd, prevG, nextG, tRay, tSeg);
                        if (tRay < sceneT) {
                            float segFade = saturate((gTravel - (s1 - 0.16)) / 0.16);
                            float w = (1.10 + R * 0.022 + tRay * 0.0040) * (0.75 + 0.45 * gatherPhase);
                            float gCore = exp(-dG / max(w, 0.35)) * 1.15 * segFade;
                            float gGlow = exp(-dG / max(w * 2.8, 1.0)) * 0.50 * segFade;
                            vec3 streamCol = mix(vec3(0.75, 0.22, 1.0), pureRedBeam, s1 * 0.72);
                            glow += (streamCol * (gCore + gGlow) + coreWhite * saturate(gCore - 0.55) * 0.6) * fadeOut;
                        }
                        prevG = nextG;
                    }
                }

                // Glowing Focal Energy Sphere: swells during gather, then compresses tightly before firing
                float tFocal;
                float dFocal = rayPointDist(vec3(0.0), rd, focalPoint, tFocal);
                if (tFocal > 0.0 && tFocal < sceneT) {
                    float swellR = planetR * (0.14 + 0.26 * gatherPhase);
                    float compressedR = mix(swellR, planetR * 0.11, compressPhase * compressPhase);
                    float pulseOrb = 0.90 + 0.10 * sin(elapsed * 18.0);
                    float orbR = compressedR * pulseOrb;
                    float intensityBoost = 1.0 + compressPhase * 2.6;
                    float orbCore = exp(-dFocal / max(orbR * 0.52, 0.5)) * 2.4 * intensityBoost;
                    float orbHalo = exp(-dFocal / max(orbR * 2.3, 1.6)) * 0.95 * (1.0 + compressPhase * 0.8);
                    vec3 orbCol = mix(pureRedBeam, vec3(0.92, 0.35, 1.0), 0.40 * (1.0 - compressPhase));
                    glow += (orbCol * (orbCore + orbHalo) + coreWhite * saturate(orbCore - 0.75) * 1.1) * gatherPhase * fadeOut;

                    // Imploding compression shock-ring around the focal sphere
                    if (compressPhase > 0.01 && compressPhase < 0.99) {
                        float ringRad = mix(planetR * 0.65, planetR * 0.12, compressPhase);
                        float compRing = exp(-abs(dFocal - ringRad) / max(planetR * 0.04, 0.5)) * sin(compressPhase * PI);
                        glow += mix(coreWhite, pureRedBeam, 0.35) * compRing * 2.2 * fadeOut;
                    }
                }
            }

            // Rainbow 4-pointed star mana particles around the planet in space
            glow += sampleManaSparkles(rd, sceneT, planetCenter, planetR * 2.8 + R * 0.6, -planetR * 2.2, planetR * 1.8, elapsed, 100.0, cosmicProg * fadeOut * otherWorldBlend);
        }

        // 1c-2. Thick Parabolic Red Mana Beams:
        // In Magic Space (otherWorldBlend > 0.5): fire from focalPoint straight into the portal
        // Back in Overworld (otherWorldBlend <= 0.5): burst straight down out of the Overworld Gate into the 7-tier circles!
        float beamPhase = saturate((chargeProg - 0.875) / 0.125);
        if (beamPhase > 0.001) {
            float planetRBeam = 42.0 + R * 0.58;
            vec3 focalDirBeam = normalize(Facing);
            vec3 focalBeam = PlanetPos + focalDirBeam * (planetRBeam * 1.65);
            vec3 magicExitEnd = PlanetPos + focalDirBeam * (planetRBeam * 4.5 + 220.0);
            bool inMagicSpace = otherWorldBlend > 0.5;
            float localBeamProg = inMagicSpace ? saturate(beamPhase / 0.48) : saturate((beamPhase - 0.40) / 0.60);

            for (int k = 0; k < 8; k++) {
                float ang = float(k) * TAU / 8.0 + elapsed * 0.16;
                float spread = R * 0.42 + 8.0;

                vec3 p0 = inMagicSpace ? focalBeam : gatePos;
                vec3 p2 = inMagicSpace
                    ? magicExitEnd + vec3(cos(ang) * 10.0, 0.0, sin(ang) * 10.0)
                    : vec3(Target.x + cos(ang + 0.6) * (R * 0.18), tierHeights[k % 7], Target.z + sin(ang + 0.6) * (R * 0.18));
                vec3 p1 = mix(p0, p2, 0.5) + vec3(cos(ang + 0.35) * spread, 0.0, sin(ang + 0.35) * spread);

                vec3 prevPt = p0;
                float travelMax = smoothstep(0.0, 0.82, localBeamProg);
                for (int seg = 1; seg <= 12; seg++) {
                    float s1 = float(seg) / 12.0;
                    if (s1 > travelMax + 0.10) break;
                    vec3 nextPt = bezier2(p0, p1, p2, s1);
                    float tRay, tSeg;
                    float dBeam = raySegDist(vec3(0.0), rd, prevPt, nextPt, tRay, tSeg);
                    if (tRay < sceneT) {
                        float segFade = saturate((travelMax - (s1 - 0.10)) / 0.10);
                        float pulseAlong = 0.72 + 0.28 * sin((s1 * 2.2 - elapsed * 3.0) * 12.0);
                        float w = (1.75 + R * 0.032 + tRay * 0.0052) * (0.82 + 0.45 * beamPhase);
                        float bCore = exp(-dBeam / max(w, 0.4)) * 1.35 * segFade * pulseAlong;
                        float bGlow = exp(-dBeam / max(w * 3.2, 1.2)) * 0.58 * segFade;
                        glow += (pureRedBeam * (bCore + bGlow) + coreWhite * saturate(bCore - 0.50) * 0.85) * fadeOut;
                    }
                    prevPt = nextPt;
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

    // 2. Detonation Phase: Spiraling Fire Pillar, Shockwave Ring & Dense Expanding Blast Smoke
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

        // 2c. Dense Billowing Ground-Anchored Blast Smoke & Mushroom Cloud
        float expandK = 1.0 - exp(-detProg * 2.6);
        float capRise = Target.y + 8.0 + R * (0.20 + 1.35 * expandK);
        vec3 capCenter = vec3(Target.x, capRise, Target.z);
        float capR = R * (0.65 + 1.10 * expandK);

        // Ground-hugging outward blast smoke cloud (anchored at Target.y, expanding outward with the blast)
        float blastSpread = R * (0.45 + 1.85 * (1.0 - exp(-detProg * 2.2)));
        vec3 groundCloudCenter = vec3(Target.x, Target.y + 1.6 + R * 0.10 * expandK, Target.z);
        float groundCloudR = blastSpread + R * 0.55;

        vec3 ocG = -groundCloudCenter;
        float bG = dot(ocG, rd);
        float cG = dot(ocG, ocG) - groundCloudR * groundCloudR;
        float discG = bG * bG - cG;
        if (discG > 0.0) {
            float tNear = max(0.0, -bG - sqrt(discG));
            float tFar = min(sceneT, -bG + sqrt(discG));
            if (tFar > tNear) {
                float stepLen = (tFar - tNear) / 8.0;
                vec3 accum = vec3(0.0);
                float trans = 1.0;
                for (int i = 0; i < 8; i++) {
                    float tm = tNear + (float(i) + 0.5) * stepLen;
                    vec3 pos = rd * tm;
                    vec3 q = pos - groundCloudCenter;
                    q.y *= 2.1;
                    float radial = length(q.xz) / max(groundCloudR, 1.0);
                    float dRing = length(vec2(radial - 0.58 * expandK, q.y / max(R * 0.65, 5.0)));
                    float nTex = texture(NoiseTile, fract(pos.xz * 0.014 - vec2(elapsed * 0.09, elapsed * 0.06))).r;
                    float n = mix(fbm3(pos * 0.052 - vec3(0.0, elapsed * 1.1, 0.0)), nTex, 0.45);
                    float density = saturate(1.28 - dRing * 1.05 + (n - 0.42) * 1.05);
                    if (density > 0.02) {
                        float heat = saturate((1.0 - detProg * 1.45) * (0.45 + n * 0.85));
                        vec3 smokeCol = vec3(0.18, 0.16, 0.17) * (0.60 + 0.65 * n);
                        vec3 emberCol = mix(fireCrimson, fireGold, heat);
                        vec3 sampleCol = mix(smokeCol, emberCol, heat * 0.78);
                        float alpha = saturate(density * 0.88 * fade);
                        accum += trans * sampleCol * alpha * 1.45;
                        trans *= (1.0 - alpha);
                    }
                }
                base = base * trans + accum;
            }
        }

        // Massive Rising Mushroom Cap
        vec3 oc = -capCenter;
        float bProj = dot(oc, rd);
        float cDist = dot(oc, oc) - (capR * 1.50) * (capR * 1.50);
        float disc = bProj * bProj - cDist;
        if (disc > 0.0) {
            float tNear = max(0.0, -bProj - sqrt(disc));
            float tFar = min(sceneT, -bProj + sqrt(disc));
            if (tFar > tNear) {
                float stepLen = (tFar - tNear) / 8.0;
                vec3 accum = vec3(0.0);
                float trans = 1.0;
                for (int i = 0; i < 8; i++) {
                    float tm = tNear + (float(i) + 0.5) * stepLen;
                    vec3 pos = rd * tm;
                    vec3 q = pos - capCenter;
                    q.y *= 1.40;
                    float dCap = length(q) / max(capR, 1.0);
                    float nTex = texture(NoiseTile, fract(pos.xz * 0.012 + vec2(elapsed * 0.06, -elapsed * 0.04))).r;
                    float n = mix(fbm3(pos * 0.052 - vec3(0.0, elapsed * 1.3, 0.0)), nTex, 0.45);
                    float density = saturate(1.32 - dCap + (n - 0.42) * 1.00);
                    if (density > 0.02) {
                        float heat = saturate((1.0 - detProg * 1.25) * (0.5 + n * 0.8));
                        vec3 smokeCol = vec3(0.16, 0.14, 0.15) * (0.60 + 0.65 * n);
                        vec3 emberCol = mix(fireCrimson, fireGold, heat);
                        vec3 sampleCol = mix(smokeCol, emberCol, heat * density);
                        float alpha = saturate(density * 0.86 * fade);
                        accum += trans * sampleCol * alpha * 1.50;
                        trans *= (1.0 - alpha);
                    }
                }
                base = base * trans + accum;
            }
        }
    }

    // 3. Rainbow 4-Pointed Star Mana Particles (✦) across ALL animation phases (~1.0 block size)
    float activeSparkle = chargeProg > 0.001
        ? (detProg > 0.0 ? (1.0 - smoothstep(0.0, 0.90, detProg)) : saturate(chargeProg * 3.0))
        : 0.0;
    // Around Caster's foot magic circle
    glow += sampleManaSparkles(rd, sceneT, Caster, 6.0, 0.3, 6.0, elapsed, 200.0, activeSparkle * (1.0 - spaceBlend) * 0.85);
    // Around Target's 7-tier magic circles & detonation area
    glow += sampleManaSparkles(rd, sceneT, Target, R * 1.55 + 18.0, 1.5, 82.0 + R * 0.85, elapsed, 0.0, activeSparkle * (1.0 - spaceBlend * 0.65));
    // Around White Magic Circle Gate in space
    glow += sampleManaSparkles(rd, sceneT, gatePos, 85.0 + R * 0.8, -120.0, 120.0, elapsed, 300.0, activeSparkle * spaceBlend * 0.90);

    vec3 col = base + glow;
    col = mix(col, coreWhite, saturate(flash * 0.78));

    fragColor = vec4(col, 1.0);
}
