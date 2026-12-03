package sonsensan.the_shooting_explosion;

import com.mojang.logging.LogUtils;
import cyou.rimuru.rimulib.mc1211.api.RimulibApi;
import net.neoforged.api.distmarker.Dist;
import net.neoforged.bus.api.IEventBus;
import net.neoforged.bus.api.SubscribeEvent;
import net.neoforged.fml.ModContainer;
import net.neoforged.fml.common.EventBusSubscriber;
import net.neoforged.fml.common.Mod;
import net.neoforged.fml.event.lifecycle.FMLClientSetupEvent;
import net.neoforged.fml.event.lifecycle.FMLCommonSetupEvent;
import net.neoforged.neoforge.common.NeoForge;
import net.neoforged.neoforge.event.server.ServerStoppingEvent;
import net.neoforged.neoforge.event.tick.ServerTickEvent;
import org.slf4j.Logger;
import sonsensan.the_shooting_explosion.client.ExplosionClient;
import sonsensan.the_shooting_explosion.net.ExplosionPacket;
import sonsensan.the_shooting_explosion.server.ExplosionManager;
import sonsensan.the_shooting_explosion.skill.ExplosionSkill;

@Mod(The_shooting_explosion.MODID)
public class The_shooting_explosion {
    public static final String MODID = "the_shooting_explosion";
    public static final Logger LOGGER = LogUtils.getLogger();

    public The_shooting_explosion(IEventBus modEventBus, ModContainer modContainer) {
        RimulibApi.connect(MODID, The_shooting_explosion.class, "1.3.1");

        ExplosionPacket.register();
        ExplosionSkill.register();

        modEventBus.addListener(this::commonSetup);
        NeoForge.EVENT_BUS.register(this);
    }

    private void commonSetup(final FMLCommonSetupEvent event) {
        LOGGER.info("SS-07 Explosion addon initialized for shooting_star_demo.");
    }

    @SubscribeEvent
    public void onServerTick(ServerTickEvent.Post event) {
        ExplosionManager.tick();
    }

    @SubscribeEvent
    public void onServerStopping(ServerStoppingEvent event) {
        ExplosionManager.clear();
    }

    @EventBusSubscriber(modid = MODID, bus = EventBusSubscriber.Bus.MOD, value = Dist.CLIENT)
    public static class ClientModEvents {
        @SubscribeEvent
        public static void onClientSetup(FMLClientSetupEvent event) {
            event.enqueueWork(ExplosionClient::init);
        }
    }
}
