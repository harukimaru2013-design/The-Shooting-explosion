package sonsensan.the_shooting_explosion.skill;

import cyou.rimuru.rimulib.mc1211.api.SkillApi;
import cyou.rimuru.rimulib.mc1211.skill.Power;
import cyou.rimuru.rimulib.mc1211.skill.Skill;
import org.lwjgl.glfw.GLFW;

/**
 * SS-07 Explosion skill definition registered into shooting_star_demo's Stellar Remote skill set.
 */
public enum ExplosionSkill implements Skill {
    EXPLOSION;

    private static final Power RADIUS_POWER = new Power(15.0F, 100.0F, 40.0F, false, 1.0F);

    public static void register() {
        SkillApi.whenRegistered("shooting_star_demo", set ->
                SkillApi.extend(set, new ExplosionSkill[]{EXPLOSION}, sonsensan.the_shooting_explosion.server.ExplosionManager::cast)
        );
    }

    @Override
    public String id() {
        return "explosion";
    }

    @Override
    public String tier() {
        return "SS-07";
    }

    @Override
    public String title() {
        return "Explosion";
    }

    @Override
    public int color() {
        return 0xFFFF5E1A;
    }

    @Override
    public boolean colorPicker() {
        return true;
    }

    @Override
    public int cooldown() {
        return 160;
    }

    @Override
    public int duration() {
        return 250;
    }

    @Override
    public int defaultKey() {
        return GLFW.GLFW_KEY_UNKNOWN;
    }

    @Override
    public boolean locksTarget() {
        return true;
    }

    @Override
    public Power power() {
        return RADIUS_POWER;
    }

    @Override
    public String powerKey() {
        return "radius";
    }

    @Override
    public float warnAbove() {
        return 75.0F;
    }

    @Override
    public boolean powerSliders() {
        return true;
    }

    @Override
    public boolean speedSlider() {
        return true;
    }
}
