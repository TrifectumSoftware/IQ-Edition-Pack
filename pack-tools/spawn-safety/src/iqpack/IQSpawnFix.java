package iqpack;

import cpw.mods.fml.common.FMLCommonHandler;
import cpw.mods.fml.common.Mod;
import cpw.mods.fml.common.event.FMLPreInitializationEvent;
import cpw.mods.fml.common.eventhandler.SubscribeEvent;
import net.minecraft.entity.player.EntityPlayer;
import net.minecraft.entity.player.EntityPlayerMP;
import net.minecraft.util.ChatComponentText;
import net.minecraft.util.ChunkCoordinates;
import net.minecraft.world.World;
import net.minecraftforge.common.MinecraftForge;
import net.minecraftforge.event.entity.living.LivingEvent.LivingUpdateEvent;

@Mod(modid = "iqspawnfix", name = "IQ Pack Spawn Fix", version = "1.0", acceptableRemoteVersions = "*")
public class IQSpawnFix {

    @Mod.EventHandler
    public void preInit(FMLPreInitializationEvent event) {
        MinecraftForge.EVENT_BUS.register(this);
        FMLCommonHandler.instance().bus().register(this);
    }

    @SubscribeEvent
    public void onLivingUpdate(LivingUpdateEvent event) {
        if (!(event.entityLiving instanceof EntityPlayer)) return;
        EntityPlayer player = (EntityPlayer) event.entityLiving;
        World world = player.worldObj;
        if (world.isRemote || world.provider.dimensionId != 0) return;
        if (player.posY >= 0.5D) return;
        rescueToSurface(player, world);
    }

    @SubscribeEvent
    public void onPlayerTick(cpw.mods.fml.common.gameevent.TickEvent.PlayerTickEvent event) {
        if (event.phase != cpw.mods.fml.common.gameevent.TickEvent.Phase.START) return;
        EntityPlayer player = event.player;
        World world = player.worldObj;
        if (world.isRemote || world.provider.dimensionId != 0) return;
        if (player.posY >= 0.5D) return;
        rescueToSurface(player, world);
    }

    private void rescueToSurface(EntityPlayer player, World world) {
        int x = (int) Math.floor(player.posX);
        int z = (int) Math.floor(player.posZ);
        int top = safeTop(world, x, z);
        if (top <= 0) {
            ChunkCoordinates spawn = world.getSpawnPoint();
            if (spawn != null) {
                x = spawn.posX;
                z = spawn.posZ;
                top = safeTop(world, x, z);
            }
        }
        int safeY = top > 0 ? top + 1 : 80;
        // Repair an invalid world spawn (e.g. spawnY = -1) so respawns are safe too.
        try {
            if (world.getWorldInfo().getSpawnY() <= 0) {
                world.getWorldInfo().setSpawnPosition(x, safeY, z);
            }
        } catch (Throwable ignored) {
        }
        player.setPositionAndUpdate(x + 0.5D, safeY, z + 0.5D);
        player.motionX = 0.0D;
        player.motionY = 0.0D;
        player.motionZ = 0.0D;
        player.fallDistance = 0.0F;
        if (player instanceof EntityPlayerMP) {
            ((EntityPlayerMP) player).addChatMessage(new ChatComponentText("[IQ Pack] Moved you out of the void to the surface."));
        }
    }

    private int safeTop(World world, int x, int z) {
        try {
            return world.getTopSolidOrLiquidBlock(x, z);
        } catch (Throwable t) {
            return -1;
        }
    }
}
