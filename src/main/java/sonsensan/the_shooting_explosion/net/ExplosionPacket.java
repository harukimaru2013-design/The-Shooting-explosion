package sonsensan.the_shooting_explosion.net;

import cyou.rimuru.rimulib.mc1211.api.NetApi;
import cyou.rimuru.rimulib.mc1211.net.RimuPacket;
import net.minecraft.network.FriendlyByteBuf;
import net.minecraft.resources.ResourceLocation;
import net.minecraft.world.phys.Vec3;
import sonsensan.the_shooting_explosion.The_shooting_explosion;

import java.util.UUID;

/**
 * Network packet synchronizing a cast of SS-07 Explosion from server to nearby clients.
 */
public record ExplosionPacket(
        int castId,
        UUID casterId,
        double targetX,
        double targetY,
        double targetZ,
        double casterX,
        double casterY,
        double casterZ,
        float radius,
        float speed,
        int color
) {
    public static final RimuPacket<ExplosionPacket> TYPE = NetApi.packet(
            ResourceLocation.fromNamespaceAndPath(The_shooting_explosion.MODID, "explosion"),
            ExplosionPacket.class,
            ExplosionPacket::encode,
            ExplosionPacket::decode
    );

    public static void register() {
        NetApi.toClient(TYPE);
    }

    public static void encode(ExplosionPacket pkt, FriendlyByteBuf buf) {
        buf.writeVarInt(pkt.castId);
        buf.writeUUID(pkt.casterId);
        buf.writeDouble(pkt.targetX);
        buf.writeDouble(pkt.targetY);
        buf.writeDouble(pkt.targetZ);
        buf.writeDouble(pkt.casterX);
        buf.writeDouble(pkt.casterY);
        buf.writeDouble(pkt.casterZ);
        buf.writeFloat(pkt.radius);
        buf.writeFloat(pkt.speed);
        buf.writeInt(pkt.color);
    }

    public static ExplosionPacket decode(FriendlyByteBuf buf) {
        return new ExplosionPacket(
                buf.readVarInt(),
                buf.readUUID(),
                buf.readDouble(),
                buf.readDouble(),
                buf.readDouble(),
                buf.readDouble(),
                buf.readDouble(),
                buf.readDouble(),
                buf.readFloat(),
                buf.readFloat(),
                buf.readInt()
        );
    }

    public Vec3 target() {
        return new Vec3(targetX, targetY, targetZ);
    }

    public Vec3 casterPos() {
        return new Vec3(casterX, casterY, casterZ);
    }
}
