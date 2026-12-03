package sonsensan.the_shooting_explosion.client;

import cyou.rimuru.rimulib.mc1211.client.api.FxApi;
import cyou.rimuru.rimulib.mc1211.client.api.MenuApi;
import cyou.rimuru.rimulib.mc1211.client.api.NetClientApi;
import cyou.rimuru.rimulib.mc1211.client.net.RimuNetClient;
import cyou.rimuru.rimulib.mc1211.client.render.ScreenFx;
import net.minecraft.client.Minecraft;
import net.minecraft.core.particles.ParticleTypes;
import net.minecraft.util.Mth;
import net.minecraft.world.phys.Vec3;
import net.neoforged.neoforge.client.event.ClientPlayerNetworkEvent;
import net.neoforged.neoforge.client.event.ClientTickEvent;
import net.neoforged.neoforge.common.NeoForge;
import sonsensan.the_shooting_explosion.The_shooting_explosion;
import sonsensan.the_shooting_explosion.net.ExplosionPacket;
import sonsensan.the_shooting_explosion.skill.ExplosionSkill;

import java.util.ArrayList;
import java.util.Iterator;
import java.util.List;

/**
 * Client-side VFX controller for SS-07 Explosion using rimulib FxApi and ScreenFx.
 */
public final class ExplosionClient {
    private static final List<ClientExplosion> ACTIVE = new ArrayList<>();
    private static final double CHARGE_SECONDS = 6.0;
    private static final double TOTAL_SECONDS = 12.5;
    private static boolean initialized = false;

    private ExplosionClient() {}

    public static void init() {
        if (initialized) {
            return;
        }
        initialized = true;

        NetClientApi.receive(ExplosionPacket.TYPE, ExplosionClient::onPacket);
        FxApi.stage(The_shooting_explosion.MODID).add(ExplosionClient::drawFrame);

        NeoForge.EVENT_BUS.addListener(ExplosionClient::onClientTick);
        NeoForge.EVENT_BUS.addListener(ExplosionClient::onLoggingOut);
    }

    private static void onPacket(ExplosionPacket pkt, RimuNetClient.Context ctx) {
        Minecraft mc = ctx.client();
        mc.execute(() -> {
            int color = MenuApi.color(ExplosionSkill.EXPLOSION);
            if ((color & 0x00FFFFFF) == 0) {
                color = pkt.color();
            }
            ACTIVE.add(new ClientExplosion(
                    pkt.target(),
                    pkt.casterPos(),
                    pkt.radius(),
                    pkt.speed(),
                    color,
                    System.nanoTime()
            ));
        });
    }

    private static void onLoggingOut(ClientPlayerNetworkEvent.LoggingOut event) {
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

        long now = System.nanoTime();
        Iterator<ClientExplosion> it = ACTIVE.iterator();
        while (it.hasNext()) {
            ClientExplosion exp = it.next();
            double elapsed = exp.elapsedSeconds(now);
            if (elapsed >= TOTAL_SECONDS) {
                it.remove();
                continue;
            }

            // Spawn ambient embers & rising sparks during detonation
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
        Vec3 camPos = frame.camera().position();
        ScreenFx screen = frame.screen();

        for (ClientExplosion exp : ACTIVE) {
            double elapsed = exp.elapsedSeconds(now);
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

            // Screen post-processing & camera shake
            if (elapsed < CHARGE_SECONDS) {
                float build = chargeProg * chargeProg;
                screen.vignette = Math.max(screen.vignette, 0.42F * build);
                screen.vignetteR = 1.0F;
                screen.vignetteG = 0.25F;
                screen.vignetteB = 0.05F;
                screen.shake = Math.max(screen.shake, 0.14F * build);
                screen.bloom = Math.max(screen.bloom, 0.45F * build);
                if (chargeProg > 0.88F) {
                    float pinch = (chargeProg - 0.88F) / 0.12F;
                    screen.zoomBlur = Math.max(screen.zoomBlur, 0.25F * pinch);
                }
            } else {
                float shakeDecay = (float) Math.exp(-post * 0.85);
                screen.shake = Math.max(screen.shake, 1.65F * shakeDecay);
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
            float r = ((exp.color >> 16) & 0xFF) / 255.0F;
            float g = ((exp.color >> 8) & 0xFF) / 255.0F;
            float b = (exp.color & 0xFF) / 255.0F;

            frame.pass("explosion", u -> {
                u.texture("MagicCircle", "fx/magic_circle.png");
                u.texture("FireBeam", "fx/fire_beam.png");
                u.texture("RuneRing", "fx/rune_ring.png");
                u.texture("NoiseTile", "fx/noise_tile.png");
                u.f1("Time", (float) elapsed);
                u.v3("Target", relTarget);
                u.v3("Caster", relCaster);
                u.f4("P0", exp.radius, (float) elapsed, exp.speed, chargeProg);
                u.f4("P1", detProg, flash, pillar, shockwaveR);
                u.f4("P2", r, g, b, 1.0F);
            });
        }
    }

    private static final class ClientExplosion {
        final Vec3 target;
        final Vec3 casterPos;
        final float radius;
        final float speed;
        final int color;
        final long startNano;
        boolean flashed = false;

        ClientExplosion(Vec3 target, Vec3 casterPos, float radius, float speed, int color, long startNano) {
            this.target = target;
            this.casterPos = casterPos;
            this.radius = radius;
            this.speed = speed;
            this.color = color;
            this.startNano = startNano;
        }

        double elapsedSeconds(long nowNano) {
            return ((nowNano - startNano) / 1_000_000_000.0) * speed;
        }
    }
}
