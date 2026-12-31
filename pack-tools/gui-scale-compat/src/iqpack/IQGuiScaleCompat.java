package iqpack;

import java.lang.reflect.Field;
import java.lang.reflect.Method;

import com.github.basdxz.rightproperguiscale.GUIScale;

import cpw.mods.fml.common.Mod;
import cpw.mods.fml.common.event.FMLPreInitializationEvent;
import cpw.mods.fml.common.eventhandler.SubscribeEvent;
import net.minecraftforge.client.event.GuiScreenEvent;
import net.minecraftforge.common.MinecraftForge;

@Mod(modid = "iqguiscalecompat", name = "IQ GUI Scale Compat", version = "1.0", acceptableRemoteVersions = "*")
public class IQGuiScaleCompat {

    private Method getMinecraft;
    private Field gameSettings;
    private Field guiScale;
    private Field displayWidth;
    private Field displayHeight;

    @Mod.EventHandler
    public void preInit(FMLPreInitializationEvent event) {
        try {
            Class<?> minecraftClass = Class.forName("net.minecraft.client.Minecraft");
            getMinecraft = method(minecraftClass, "func_71410_x", "getMinecraft");
            gameSettings = field(minecraftClass, "field_71474_y", "gameSettings");
            displayWidth = field(minecraftClass, "field_71443_c", "displayWidth");
            displayHeight = field(minecraftClass, "field_71440_d", "displayHeight");
            guiScale = field(Class.forName("net.minecraft.client.settings.GameSettings"), "field_74335_Z", "guiScale");
        } catch(Throwable t) {
            throw new RuntimeException("Failed to resolve Minecraft GUI fields", t);
        }
        MinecraftForge.EVENT_BUS.register(this);
    }

    @SubscribeEvent
    public void onInitGui(GuiScreenEvent.InitGuiEvent.Post event) {
        try {
            Object mc = getMinecraft.invoke(null);
            if(mc == null) return;
            Object settings = gameSettings.get(mc);
            if(settings == null) return;
            int current = guiScale.getInt(settings);
            float value = GUIScale.value();
            if(value > 3.0F) {
                int fixed = Math.round(value);
                if(current == fixed) return;
                if(current == GUIScale.vanillaValue()) {
                    guiScale.setInt(settings, fixed);
                    return;
                }
            }
            if(current == GUIScale.vanillaValue()) return;
            float target = current;
            if(current == 0 && value <= 3.0F) {
                target = Math.min(displayWidth.getInt(mc) / 320.0F, displayHeight.getInt(mc) / 240.0F);
                if(target < 1.0F) target = 1.0F;
            }
            GUIScale.set(target);
            if(GUIScale.value() > 3.0F) guiScale.setInt(settings, Math.round(GUIScale.value()));
        } catch(Throwable ignored) {
        }
    }

    private static Field field(Class<?> type, String... names) throws NoSuchFieldException {
        for(String name : names) {
            try {
                Field field = type.getDeclaredField(name);
                field.setAccessible(true);
                return field;
            } catch(NoSuchFieldException ignored) {
            }
        }
        throw new NoSuchFieldException(type.getName());
    }

    private static Method method(Class<?> type, String... names) throws NoSuchMethodException {
        for(String name : names) {
            try {
                Method method = type.getDeclaredMethod(name);
                method.setAccessible(true);
                return method;
            } catch(NoSuchMethodException ignored) {
            }
        }
        throw new NoSuchMethodException(type.getName());
    }
}
