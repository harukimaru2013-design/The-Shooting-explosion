package sonsensan.the_shooting_explosion.server;

import cyou.rimuru.rimulib.mc1211.api.AimApi;
import cyou.rimuru.rimulib.mc1211.api.CarveApi;
import cyou.rimuru.rimulib.mc1211.api.EraseApi;
import cyou.rimuru.rimulib.mc1211.api.NetApi;
import cyou.rimuru.rimulib.mc1211.erase.ErasePolicy;
import cyou.rimuru.rimulib.mc1211.skill.Tuning;
import net.minecraft.core.particles.ParticleTypes;
import net.minecraft.server.level.ServerLevel;
import net.minecraft.server.level.ServerPlayer;
import net.minecraft.sounds.SoundEvents;
import net.minecraft.sounds.SoundSource;
import net.minecraft.util.Mth;
import net.minecraft.world.damagesource.DamageTypes;
import net.minecraft.world.entity.Entity;
import net.minecraft.world.entity.EntityType;
import net.minecraft.world.entity.LightningBolt;
import net.minecraft.world.level.block.Blocks;
import net.minecraft.world.level.block.state.BlockState;
import net.minecraft.world.phys.AABB;
import net.minecraft.world.phys.Vec3;
import sonsensan.the_shooting_explosion.net.ExplosionPacket;
import sonsensan.the_shooting_explosion.skill.ExplosionSkill;

import java.util.ArrayList;
import java.util.Iterator;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.atomic.AtomicInteger;

/**
 * Server-side scheduler and destructive logic for SS-07 Explosion.
 */
public final class ExplosionManager {
    private static final List<ActiveExplosion> ACTIVE = new ArrayList<>();
    private static final AtomicInteger NEXT_ID = new AtomicInteger(1);

    private static final double CHARGE_SECONDS = 12.0;
    private static final double TOTAL_SECONDS = 19.0;
    private static final double SYNC_RANGE_SQR = 512.0 * 512.0;

    private ExplosionManager() {}

    public static boolean cast(ServerPlayer player, ExplosionSkill skill, Tuning tuning) {
        if (!(player.level() instanceof ServerLevel level)) {
            return false;
        }

        Tuning clamped = tuning.clampFor(skill);
        float radius = Mth.clamp(clamped.power(), 10.0F, 150.0F);
        float speed = Mth.clamp(clamped.speed(), 0.25F, 4.0F);
        float damage = clamped.damage();
        boolean erases = clamped.erases();

        Vec3 target = AimApi.ground(player, 240.0, 48.0);
        Vec3 casterPos = player.position();
        int castId = NEXT_ID.getAndIncrement();

        ActiveExplosion active = new ActiveExplosion(
                castId,
                level,
                player.getUUID(),
                target,
                radius,
                speed,
                damage,
                erases
        );
        ACTIVE.add(active);

        ExplosionPacket packet = new ExplosionPacket(
                castId,
                player.getUUID(),
                target.x, target.y, target.z,
                casterPos.x, casterPos.y, casterPos.z,
                radius,
                speed,
                skill.color()
        );
        for (ServerPlayer nearby : level.players()) {
            if (nearby.position().distanceToSqr(target) <= SYNC_RANGE_SQR || nearby == player) {
                if (NetApi.canSend(nearby, ExplosionPacket.TYPE)) {
                    NetApi.send(nearby, packet);
                }
            }
        }

        level.playSound(null, target.x, target.y, target.z, SoundEvents.BEACON_ACTIVATE, SoundSource.PLAYERS, 4.0F, 0.7F);
        level.playSound(null, casterPos.x, casterPos.y, casterPos.z, SoundEvents.ENCHANTMENT_TABLE_USE, SoundSource.PLAYERS, 2.0F, 0.85F);
        return true;
    }

    public static void tick() {
        Iterator<ActiveExplosion> it = ACTIVE.iterator();
        while (it.hasNext()) {
            ActiveExplosion exp = it.next();
            if (exp.tick()) {
                it.remove();
            }
        }
    }

    public static void clear() {
        for (ActiveExplosion exp : ACTIVE) {
            if (exp.cut != null) {
                exp.cut.cancel();
            }
        }
        ACTIVE.clear();
    }

    private static final class ActiveExplosion {
        final int castId;
        final ServerLevel level;
        final UUID casterId;
        final Vec3 target;
        final float radius;
        final float speed;
        final float damage;
        final boolean erases;

        int ticks = 0;
        boolean detonated = false;
        CarveApi.Cut cut = null;

        ActiveExplosion(int castId, ServerLevel level, UUID casterId, Vec3 target, float radius, float speed, float damage, boolean erases) {
            this.castId = castId;
            this.level = level;
            this.casterId = casterId;
            this.target = target;
            this.radius = radius;
            this.speed = speed;
            this.damage = damage;
            this.erases = erases;
        }

        boolean tick() {
            ticks++;
            double elapsedSec = (ticks / 20.0) * speed;

            // Periodic charge rumble particles on server for players without custom shaders or far away
            if (!detonated && ticks % 4 == 0) {
                double progress = Mth.clamp(elapsedSec / CHARGE_SECONDS, 0.0, 1.0);
                double ringR = radius * (0.85 - 0.55 * progress);
                for (int i = 0; i < 8; i++) {
                    double angle = (ticks * 0.25) + (i * Math.PI * 2.0 / 8.0);
                    double px = target.x + Math.cos(angle) * ringR;
                    double pz = target.z + Math.sin(angle) * ringR;
                    level.sendParticles(ParticleTypes.FLAME, px, target.y + 0.5 + progress * 12.0, pz, 1, 0.1, 0.2, 0.1, 0.02);
                }
            }

            if (!detonated && elapsedSec >= CHARGE_SECONDS) {
                detonate();
                detonated = true;
            }

            if (cut != null && !cut.done()) {
                cut.tick();
            }

            return elapsedSec >= TOTAL_SECONDS && (cut == null || cut.done());
        }

        private void detonate() {
            ServerPlayer caster = level.getServer().getPlayerList().getPlayer(casterId);

            // Sounds & lightning impact
            level.playSound(null, target.x, target.y, target.z, SoundEvents.GENERIC_EXPLODE.value(), SoundSource.BLOCKS, 12.0F, 0.55F);
            level.playSound(null, target.x, target.y, target.z, SoundEvents.LIGHTNING_BOLT_THUNDER, SoundSource.WEATHER, 10.0F, 0.65F);
            level.playSound(null, target.x, target.y, target.z, SoundEvents.WARDEN_SONIC_BOOM, SoundSource.PLAYERS, 8.0F, 0.5F);

            LightningBolt bolt = EntityType.LIGHTNING_BOLT.create(level);
            if (bolt != null) {
                bolt.moveTo(target.x, target.y, target.z);
                bolt.setVisualOnly(true);
                level.addFreshEntity(bolt);
            }

            // Carve a deep bowl-shaped crater with scorched rim and molten core
            final double r = radius;
            final double maxDepth = Math.min(48.0, Math.max(10.0, r * 0.42));
            final int minBuildY = level.getMinBuildHeight() + 1;

            CarveApi.Floor craterFloor = (x, z) -> {
                double dx = x + 0.5 - target.x;
                double dz = z + 0.5 - target.z;
                double dist = Math.sqrt(dx * dx + dz * dz);
                if (dist >= r) {
                    return CarveApi.UNTOUCHED;
                }
                double norm = dist / r;
                double bowl = 1.0 - norm * norm;
                int floorY = (int) Math.floor(target.y - maxDepth * bowl);
                return Math.max(minBuildY, floorY);
            };

            CarveApi.Surface scorchedSurface = (x, y, z, existing) -> {
                if (existing.isAir()) {
                    return existing;
                }
                double dx = x + 0.5 - target.x;
                double dz = z + 0.5 - target.z;
                double dist = Math.sqrt(dx * dx + dz * dz);
                double norm = dist / r;
                double hash = Math.abs(Math.sin(x * 12.9898 + z * 78.233)) % 1.0;

                if (norm < 0.22 && hash < 0.28) {
                    return Blocks.MAGMA_BLOCK.defaultBlockState();
                }
                if (norm < 0.55 && hash < 0.45) {
                    return Blocks.BLACKSTONE.defaultBlockState();
                }
                if (norm < 0.85 && hash < 0.35) {
                    return Blocks.BASALT.defaultBlockState();
                }
                return existing;
            };

            this.cut = CarveApi.flatten(level, target, r, craterFloor, scorchedSurface)
                    .named("Explosion Crater")
                    .perTick(16)
                    .start();

            // Damage / erase entities in blast radius
            double blastRadius = r * 1.25;
            AABB box = new AABB(
                    target.x - blastRadius, target.y - blastRadius, target.z - blastRadius,
                    target.x + blastRadius, target.y + blastRadius, target.z + blastRadius
            );
            ErasePolicy policy = erases
                    ? EraseApi.unmake(DamageTypes.EXPLOSION, DamageTypes.GENERIC_KILL)
                    : EraseApi.kill(DamageTypes.EXPLOSION, DamageTypes.GENERIC_KILL);

            for (Entity entity : level.getEntities((Entity) null, box, e -> !e.getUUID().equals(casterId))) {
                double dist = entity.position().distanceTo(target);
                if (dist > blastRadius) {
                    continue;
                }
                double falloff = 1.0 - (dist / blastRadius) * 0.65;
                if (erases || damage >= Tuning.MAX_DAMAGE) {
                    EraseApi.strike(policy, level, entity, caster);
                } else {
                    float hitDmg = (float) (damage * falloff);
                    EraseApi.hit(policy, level, entity, caster, Math.max(10.0F, hitDmg));
                }

                // Knockback away from epicenter
                Vec3 dir = entity.position().subtract(target);
                if (dir.lengthSqr() < 1e-4) {
                    dir = new Vec3(0, 1, 0);
                } else {
                    dir = dir.normalize();
                }
                double impulse = 3.2 * falloff;
                entity.push(dir.x * impulse, 1.2 * falloff + 0.35, dir.z * impulse);
                entity.hurtMarked = true;
            }

            // Server-side burst particles
            level.sendParticles(ParticleTypes.EXPLOSION_EMITTER, target.x, target.y + 2.0, target.z, 12, r * 0.25, 4.0, r * 0.25, 0.1);
            level.sendParticles(ParticleTypes.CAMPFIRE_COSY_SMOKE, target.x, target.y + 4.0, target.z, 60, r * 0.3, 6.0, r * 0.3, 0.08);
        }
    }
}
