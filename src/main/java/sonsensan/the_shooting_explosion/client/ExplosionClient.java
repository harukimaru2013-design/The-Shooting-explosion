package sonsensan.the_shooting_explosion.client;

import cyou.rimuru.rimulib.mc1211.client.api.FilmApi;
import cyou.rimuru.rimulib.mc1211.client.api.FxApi;
import cyou.rimuru.rimulib.mc1211.client.api.MenuApi;
import cyou.rimuru.rimulib.mc1211.client.api.NetClientApi;
import cyou.rimuru.rimulib.mc1211.client.cinematic.CameraPose;
import cyou.rimuru.rimulib.mc1211.client.cinematic.Cutscene;
import cyou.rimuru.rimulib.mc1211.client.cinematic.Shot;
import cyou.rimuru.rimulib.mc1211.client.cinematic.Subject;
import cyou.rimuru.rimulib.mc1211.client.net.RimuNetClient;
import cyou.rimuru.rimulib.mc1211.client.render.ScreenFx;
import net.minecraft.client.Minecraft;
import net.minecraft.core.particles.ParticleTypes;
import net.minecraft.util.Mth;
import net.minecraft.world.entity.Entity;
import net.minecraft.world.phys.Vec3;
import net.neoforged.neoforge.client.event.ClientPlayerNetworkEvent;
import net.neoforged.neoforge.client.event.ClientTickEvent;
import net.neoforged.neoforge.common.NeoForge;import sonsensan.the_shooting_explosion.The_shooting_explosion;
import sonsensan.the_shooting_explosion.net.ExplosionPacket;
import sonsensan.the_shooting_explosion.skill.ExplosionSkill;

import java.util.ArrayList;
import java.util.Iterator;
import java.util.List;

/**
 * Client-side VFX & portal-teleport cutscene controller for SS-07 Explosion.
 * 1. Foot circle -> camera looks straight down from above (真上から俯瞰) and rises tier-by-tier above the 7 circles.
 * 2. White Hexagram Gate appears right in front of the camera (~30 blocks above tier 7) with the same top-down orientation.
 * 3. Entering the Gate teleports actual camera coordinates far away (y + 8000, x + 4000, z - 4000) into Magic World's Space.
 * 4. Purple Mana Planet gathers & compresses thick mana -> fires parabolic beams -> camera rides back through Gate to impact.
 */
public final class ExplosionClient {
    private static final List<ClientExplosion> ACTIVE = new ArrayList<>();
    private static final double CHARGE_SECONDS = 12.0;
    private static final double TOTAL_SECONDS = 19.0;
    private static boolean initialized = false;

    private ExplosionClient() {}

    public static void init() {
        if (initialized) {
            return;
        }
        initialized = true;

        NetClientApi.receive(ExplosionPacket.TYPE, ExplosionClient::onPacket);
        FxApi.stage(The_shooting_explosion.MODID).add(ExplosionClient::drawFrame);
        FilmApi.holdInput(FilmApi::active);

        NeoForge.EVENT_BUS.addListener(ExplosionClient::onClientTick);
        NeoForge.EVENT_BUS.addListener(ExplosionClient::onLoggingOut);
    }

    private static Vec3 flatForward(Vec3 caster, Vec3 target) {
        Vec3 flat = new Vec3(target.x - caster.x, 0.0, target.z - caster.z);
        return flat.lengthSqr() < 1e-4 ? new Vec3(0.0, 0.0, 1.0) : flat.normalize();
    }

    /**
     * Straight-down top-down camera viewing direction (真上から俯瞰).
     */
    private static Vec3 steadyViewDir(Vec3 dir) {
        return new Vec3(dir.x * 0.08, -1.0, dir.z * 0.08).normalize();
    }

    /**
     * White Hexagram Gate center: 100 blocks above the 7th magic circle.
     */
    private static Vec3 gateWorldPos(Vec3 target, float radius) {
        double topCircleY = 72.0 + radius * 0.78;
        return target.add(0.0, topCircleY + 100.0, 0.0);
    }

    /**
     * Purple Mana Planet in Magic World's Space: teleported far away in empty sky (no terrain anywhere near it!).
     */
    private static Vec3 planetWorldPos(Vec3 target) {
        return target.add(4000.0, 8000.0, -4000.0);
    }

    private static Vec3 bezier2(Vec3 p0, Vec3 p1, Vec3 p2, float s) {
        Vec3 a = p0.lerp(p1, s);
        Vec3 b = p1.lerp(p2, s);
        return a.lerp(b, s);
    }

    private static float smooth(float k) {
        float c = Mth.clamp(k, 0.0F, 1.0F);
        return c * c * (3.0F - 2.0F * c);
    }

    private static float steppedRise(float k, int steps) {
        float scaled = Mth.clamp(k, 0.0F, 1.0F) * steps;
        int idx = Math.min((int) Math.floor(scaled), steps - 1);
        float frac = scaled - idx;
        return (idx + Mth.lerp(0.35F, frac, smooth(frac))) / (float) steps;
    }

    private static void onPacket(ExplosionPacket pkt, RimuNetClient.Context ctx) {
        Minecraft mc = ctx.client();
        mc.execute(() -> {
            int color = MenuApi.color(ExplosionSkill.EXPLOSION);
            if ((color & 0x00FFFFFF) == 0) {
                color = pkt.color();
            }

            ClientExplosion exp = new ClientExplosion(
                    pkt.target(),
                    pkt.casterPos(),
                    pkt.radius(),
                    pkt.speed(),
                    color,
                    System.nanoTime()
            );

            if (mc.level != null) {
                Entity caster = mc.level.getPlayerByUUID(pkt.casterId());
                if (caster == null) {
                    caster = mc.player;
                }
                if (caster != null) {
                    Subject subject = FilmApi.follow(caster, pkt.target());
                    exp.subject = subject;
                    startCosmicCutscene(exp, subject);
                }
            }

            ACTIVE.add(exp);
        });
    }

    private static void startCosmicCutscene(ClientExplosion exp, Subject subject) {
        final Vec3 target = exp.target;
        final Vec3 caster = exp.casterPos;
        final float r = exp.radius;
        final Vec3 dir = flatForward(caster, target);
        final Vec3 right = new Vec3(-dir.z, 0.0, dir.x);
        final Vec3 viewDir = steadyViewDir(dir);

        final Vec3 gate = gateWorldPos(target, r);
        final Vec3 planet = planetWorldPos(target);

        // Shot 1: Foot circle -> start low above Tier 1 (y + 16) and rise tier-by-tier straight up to gatePrePos looking straight down!
        final Vec3 footView = caster.subtract(dir.scale(4.2)).add(right.scale(2.8)).add(0.0, 2.4, 0.0);
        final Vec3 riseStart = target.add(0.0, 16.0, 0.0).subtract(viewDir.scale(4.0));
        final Vec3 gatePrePos = gate.subtract(viewDir.scale(24.0));

        // Shot 3 & 4: Far-away Magic World's Space coordinates (y + 8000, x + 4000, z - 4000)
        final double planetR = 42.0 + r * 0.58;
        final Vec3 magicEntryPos = planet.subtract(viewDir.scale(planetR * 4.2)).add(right.scale(planetR * 0.45));
        final Vec3 planetViewPos = planet.subtract(viewDir.scale(planetR * 2.8)).add(right.scale(planetR * 0.65)).add(0.0, -planetR * 0.30, 0.0);
        final Vec3 focalWorld = planet.add(viewDir.scale(planetR * 1.65));
        final Vec3 magicBeamCtrl = focalWorld.add(viewDir.scale(110.0)).add(right.scale(planetR * 0.65));

        // Overworld return (straight vertical drop from Gate to Target, no sideways skew)
        final Vec3 overworldBeamCtrl = gate.lerp(target, 0.50).subtract(dir.scale(r * 0.85 + 24.0));
        final Vec3 diveEnd = target.subtract(dir.scale(r * 1.65 + 44.0)).add(right.scale(r * 0.45)).add(0.0, 30.0 + r * 0.30, 0.0);

        List<Shot> shots = List.of(
                // Shot 1 (0.0s - 3.6s): Foot circle -> camera turns straight down from above (真上から俯瞰) and rises tier-by-tier above all 7 circles
                FilmApi.sweep(0, 72, 6, (sub, partial, k) -> {
                    if (k < 0.22F) {
                        float fk = k / 0.22F;
                        Vec3 pos = footView.lerp(riseStart, smooth(fk));
                        Vec3 look = caster.add(0.0, 1.4, 0.0).lerp(riseStart.add(viewDir.scale(35.0)), smooth(fk));
                        return new CameraPose(pos, look, Mth.lerp(fk, 68.0F, 76.0F), 0.0F);
                    } else {
                        float rk = (k - 0.22F) / 0.78F;
                        float stepK = steppedRise(rk, 7);
                        Vec3 pos = riseStart.lerp(gatePrePos, stepK);
                        Vec3 look = pos.add(viewDir.scale(35.0));
                        return new CameraPose(pos, look, Mth.lerp(smooth(rk), 76.0F, 72.0F), 0.0F);
                    }
                }),
                // Shot 2 (3.6s - 7.6s): Hold in front of White Gate until 6 circles -> Hexagram -> white flash -> Magic Space reveal completes, THEN enter Gate!
                FilmApi.sweep(72, 152, 8, (sub, partial, k) -> {
                    Vec3 pos;
                    float fov;
                    if (k < 0.82F) {
                        float hk = k / 0.82F;
                        pos = gatePrePos.lerp(gate.subtract(viewDir.scale(19.0)), smooth(hk));
                        fov = Mth.lerp(hk, 72.0F, 68.0F);
                    } else {
                        float dk = (k - 0.82F) / 0.18F;
                        pos = gate.subtract(viewDir.scale(19.0)).lerp(gate, smooth(dk));
                        fov = Mth.lerp(dk, 68.0F, 82.0F);
                    }
                    Vec3 look = pos.add(viewDir.scale(35.0));
                    return new CameraPose(pos, look, fov, 0.0F);
                }),
                // Shot 3 (7.6s - 10.5s): TELEPORTED to far-away Magic World's Space (y + 8000)! Purple Mana Planet & mana compression
                FilmApi.sweep(152, 210, 6, (sub, partial, k) -> {
                    Vec3 pos = magicEntryPos.lerp(planetViewPos, smooth(k));
                    Vec3 lookStart = magicEntryPos.add(viewDir.scale(40.0));
                    Vec3 lookPlanet = planet.lerp(focalWorld, 0.45);
                    Vec3 look = lookStart.lerp(lookPlanet, smooth(Mth.clamp(k * 1.5F, 0.0F, 1.0F)));
                    return new CameraPose(pos, look, Mth.lerp(k, 80.0F, 62.0F), Mth.lerp(smooth(k), 0.0F, -4.0F));
                }),
                // Shot 4 (10.5s - 12.0s): Beams fire straight down from Planet -> first half in Magic Space, second half bursts out of Gate to Target
                FilmApi.sweep(210, 240, 4, (sub, partial, k) -> {
                    if (k < 0.45F) {
                        float mk = k / 0.45F;
                        Vec3 pos = planetViewPos.lerp(magicBeamCtrl, smooth(mk));
                        Vec3 look = focalWorld.lerp(focalWorld.add(viewDir.scale(180.0)), mk);
                        return new CameraPose(pos, look, Mth.lerp(mk, 62.0F, 76.0F), Mth.lerp(mk, -4.0F, 0.0F));
                    } else {
                        float ok = (k - 0.45F) / 0.55F;
                        Vec3 pos = bezier2(gate.subtract(dir.scale(24.0)), overworldBeamCtrl, diveEnd, ok);
                        Vec3 look = gate.lerp(target.add(0.0, 18.0, 0.0), smooth(Mth.clamp(ok * 1.15F, 0.0F, 1.0F)));
                        float fov = 76.0F - 4.0F * ok;
                        return new CameraPose(pos, look, fov, 0.0F);
                    }
                }),
                // Shot 5 (12.0s - 19.0s): Wide-angle detonation, fire pillar & dense expanding blast smoke
                FilmApi.sweep(240, 380, 6, (sub, partial, k) -> {
                    Vec3 pullBack = diveEnd.subtract(dir.scale(r * 0.50 * k + 22.0 * k)).add(0.0, 18.0 * k, 0.0);
                    Vec3 look = target.add(0.0, 18.0 + r * 0.35 * k, 0.0);
                    return new CameraPose(pullBack, look, Mth.lerp(k, 74.0F, 68.0F), 0.0F);
                })
        );

        Cutscene cutscene = FilmApi.film(subject, "SS-07", "Explosion", exp.color, shots)
                .speed(exp.speed)
                .fullFrame()
                .rig((cs, pose, t, partial) -> pose);
        FilmApi.play(cutscene);
    }

    private static void onLoggingOut(ClientPlayerNetworkEvent.LoggingOut event) {
        for (ClientExplosion exp : ACTIVE) {
            if (exp.subject != null) {
                FilmApi.stop(exp.subject);
            }
        }
        ACTIVE.clear();
    }

    private static void onClientTick(ClientTickEvent.Post event) {
        if (ACTIVE.isEmpty()) {
            return;
        }
        Minecraft mc = Minecraft.getInstance();
        if (mc.isPaused() || mc.level == null) {
            return;
        }

        Iterator<ClientExplosion> it = ACTIVE.iterator();
        while (it.hasNext()) {
            ClientExplosion exp = it.next();
            double elapsed = exp.elapsedSeconds();
            if (elapsed >= TOTAL_SECONDS) {
                if (exp.subject != null) {
                    FilmApi.stop(exp.subject);
                }
                it.remove();
                continue;
            }

            if (elapsed >= CHARGE_SECONDS && elapsed <= CHARGE_SECONDS + 4.5) {
                for (int i = 0; i < 6; i++) {
                    double angle = Math.random() * Math.PI * 2.0;
                    double dist = Math.random() * exp.radius * 0.75;
                    double px = exp.target.x + Math.cos(angle) * dist;
                    double pz = exp.target.z + Math.sin(angle) * dist;
                    double py = exp.target.y + Math.random() * 6.0;
                    mc.level.addParticle(ParticleTypes.LAVA, px, py, pz, 0.0, 0.4 + Math.random() * 0.5, 0.0);
                    mc.level.addParticle(ParticleTypes.FLAME, px, py, pz,
                            (Math.random() - 0.5) * 0.4, 0.5 + Math.random() * 0.9, (Math.random() - 0.5) * 0.4);
                }
            }
        }
    }

    private static void drawFrame(FxApi.Frame frame) {
        if (ACTIVE.isEmpty()) {
            return;
        }
        Minecraft mc = Minecraft.getInstance();
        if (mc.level == null) {
            return;
        }

        long now = System.nanoTime();
        boolean paused = mc.isPaused();
        Vec3 camPos = frame.camera().position();
        ScreenFx screen = frame.screen();
        boolean inCutscene = FilmApi.active();

        for (ClientExplosion exp : ACTIVE) {
            exp.advanceClock(now, paused);
            double elapsed = exp.elapsedSeconds();
            if (elapsed < 0.0 || elapsed > TOTAL_SECONDS) {
                continue;
            }

            float chargeProg = (float) Mth.clamp(elapsed / CHARGE_SECONDS, 0.0, 1.0);
            double post = Math.max(0.0, elapsed - CHARGE_SECONDS);
            double postDur = TOTAL_SECONDS - CHARGE_SECONDS;
            float detProg = (float) Mth.clamp(post / postDur, 0.0, 1.0);

            float flash = post > 0.0 ? (float) Math.exp(-post * 3.8) : 0.0F;
            float pillar = post > 0.0 ? (float) (Math.sin(Mth.clamp(post / 1.1, 0.0, 1.0) * Math.PI * 0.5) * Math.exp(-post * 0.42)) : 0.0F;
            float shockwaveR = post > 0.0 ? (float) (exp.radius * (0.2 + 1.65 * (1.0 - Math.exp(-post * 1.9)))) : 0.0F;

            Vec3 viewDir = steadyViewDir(flatForward(exp.casterPos, exp.target));
            Vec3 gateWorld = gateWorldPos(exp.target, exp.radius);
            Vec3 planetWorld = planetWorldPos(exp.target);

            // Detect Magic World's Space directly from teleported altitude (camPos.y > target.y + 3000) or chargeProg window
            double camAlt = camPos.y - exp.target.y;
            float otherWorldBlend = (detProg <= 0.0F && camAlt > 3000.0) ? 1.0F : 0.0F;

            // Screen post-processing (camera shake disabled during cutscene to prevent rattling)
            if (elapsed < CHARGE_SECONDS) {
                float build = chargeProg * chargeProg;
                screen.vignette = Math.max(screen.vignette, 0.42F * build);
                screen.vignetteR = Mth.lerp(otherWorldBlend, 1.0F, 0.48F);
                screen.vignetteG = Mth.lerp(otherWorldBlend, 0.25F, 0.12F);
                screen.vignetteB = Mth.lerp(otherWorldBlend, 0.05F, 0.85F);
                screen.bloom = Math.max(screen.bloom, 0.45F * build + 0.35F * otherWorldBlend);
                if (chargeProg > 0.545F && chargeProg < 0.585F) {
                    float warp = Mth.sin(((chargeProg - 0.545F) / 0.040F) * Mth.PI);
                    screen.zoomBlur = Math.max(screen.zoomBlur, 0.36F * warp);
                }
                if (chargeProg > 0.83F && chargeProg < 0.88F) {
                    float pinch = Mth.sin(((chargeProg - 0.83F) / 0.05F) * Mth.PI);
                    screen.zoomBlur = Math.max(screen.zoomBlur, 0.24F * pinch);
                }
            } else {
                if (!inCutscene) {
                    float shakeDecay = (float) Math.exp(-post * 1.1);
                    screen.shake = Math.max(screen.shake, 0.20F * shakeDecay);
                }
                screen.bloom = Math.max(screen.bloom, 1.35F * (float) Math.exp(-post * 0.55));
                screen.bloomWide = Math.max(screen.bloomWide, 0.85F * (float) Math.exp(-post * 0.7));
                screen.aberration = Math.max(screen.aberration, 0.9F * (float) Math.exp(-post * 1.4));
                screen.zoomBlur = Math.max(screen.zoomBlur, 0.55F * (float) Math.exp(-post * 1.8));
                screen.addVignette(exp.color, 0.45F * (float) Math.exp(-post * 0.5));
                if (!exp.flashed) {
                    exp.flashed = true;
                    screen.addFlash(0xFFFFD8A8, 1.45F);
                    screen.addImpact(1.2F, exp.color, 0.5F, 0.5F);
                }
            }

            Vec3 relTarget = exp.target.subtract(camPos);
            Vec3 relCaster = exp.casterPos.subtract(camPos);
            Vec3 relGate = gateWorld.subtract(camPos);
            Vec3 relPlanet = planetWorld.subtract(camPos);
            float r = ((exp.color >> 16) & 0xFF) / 255.0F;
            float g = ((exp.color >> 8) & 0xFF) / 255.0F;
            float b = (exp.color & 0xFF) / 255.0F;

            final float otherWorld = otherWorldBlend;
            frame.pass("explosion", u -> {
                u.texture("MagicCircle", "fx/magic_circle.png");
                u.texture("FireBeam", "fx/fire_beam.png");
                u.texture("RuneRing", "fx/rune_ring.png");
                u.texture("NoiseTile", "fx/noise_tile.png");
                u.texture("MilkyWay", "shooting_star_demo:moonfall/milky_way.jpg");
                u.f1("Time", (float) elapsed);
                u.v3("Target", relTarget);
                u.v3("Caster", relCaster);
                u.v3("Facing", viewDir);
                u.v3("Origin", relGate);
                u.v3("PlanetPos", relPlanet);
                u.f4("P0", exp.radius, (float) elapsed, exp.speed, chargeProg);
                u.f4("P1", detProg, flash, pillar, shockwaveR);
                u.f4("P2", r, g, b, 1.0F);
                u.f4("P3", otherWorld, otherWorld, 0.0F, 0.0F);
            });
        }
    }

    private static final class ClientExplosion {
        final Vec3 target;
        final Vec3 casterPos;
        final float radius;
        final float speed;
        final int color;
        long lastNano;
        double accumulatedSeconds = 0.0;
        Subject subject = null;
        boolean flashed = false;

        ClientExplosion(Vec3 target, Vec3 casterPos, float radius, float speed, int color, long startNano) {
            this.target = target;
            this.casterPos = casterPos;
            this.radius = radius;
            this.speed = speed;
            this.color = color;
            this.lastNano = startNano;
        }

        void advanceClock(long nowNano, boolean paused) {
            if (!paused && nowNano > lastNano) {
                accumulatedSeconds += ((nowNano - lastNano) / 1_000_000_000.0) * speed;
            }
            lastNano = nowNano;
        }

        double elapsedSeconds() {
            return accumulatedSeconds;
        }
    }
}
