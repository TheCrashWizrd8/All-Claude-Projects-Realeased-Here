package dev.walltracker;

import net.kyori.adventure.text.Component;
import org.bukkit.GameMode;
import org.bukkit.Location;
import org.bukkit.World;
import org.bukkit.entity.Player;
import org.bukkit.map.MapCanvas;
import org.bukkit.map.MapCursor;
import org.bukkit.map.MapCursorCollection;
import org.bukkit.map.MapRenderer;
import org.bukkit.map.MapView;
import org.bukkit.potion.PotionEffectType;

/**
 * Adds a rotating arrow for every visible player on top of whatever else draws
 * the map. It never touches pixels, so the terrain from other plugins (or
 * vanilla) is left exactly as it is.
 *
 * The renderer is contextual (rendered per viewer) so vanished players stay
 * hidden from people who can't see them.
 */
public final class PlayerCursorRenderer extends MapRenderer {

    /**
     * The Minecraft client only draws a few marker types on maps in item frames.
     * The player, red and blue arrows are all hidden there; the green "frame"
     * arrow is the only arrow that shows, so every player uses it. (Real frame
     * markers are hidden with Paper's maps.item-frame-cursor-limit: 0.)
     */
    private static final MapCursor.Type ARROW = MapCursor.Type.FRAME;

    private final MapWallTracker plugin;

    public PlayerCursorRenderer(MapWallTracker plugin) {
        super(true);
        this.plugin = plugin;
    }

    @Override
    public void render(MapView view, MapCanvas canvas, Player viewer) {
        MapCursorCollection cursors = canvas.getCursors();
        // The canvas keeps its cursors between renders, so start fresh each time.
        while (cursors.size() > 0) {
            cursors.removeCursor(cursors.getCursor(0));
        }

        World world = view.getWorld();
        if (world == null) {
            return;
        }
        int blocksPerPixel = 1 << view.getScale().getValue();
        int centreX = view.getCenterX();
        int centreZ = view.getCenterZ();
        TrackerSettings s = plugin.settings();

        for (Player p : world.getPlayers()) {
            if (p.isDead()) {
                continue;
            }
            if (!s.showSpectators() && p.getGameMode() == GameMode.SPECTATOR) {
                continue;
            }
            if (s.hideInvisible() && p.hasPotionEffect(PotionEffectType.INVISIBILITY)) {
                continue;
            }
            if (!p.equals(viewer) && !viewer.canSee(p)) {
                continue;
            }

            Location loc = p.getLocation();
            int x = CursorMath.toCursorCoord(loc.getX(), centreX, blocksPerPixel);
            if (x == Integer.MIN_VALUE) {
                continue;
            }
            int y = CursorMath.toCursorCoord(loc.getZ(), centreZ, blocksPerPixel);
            if (y == Integer.MIN_VALUE) {
                continue;
            }

            byte dir = CursorMath.toDirection(loc.getYaw());
            MapCursor cursor = s.showNames()
                    ? new MapCursor((byte) x, (byte) y, dir, ARROW, true, Component.text(p.getName()))
                    : new MapCursor((byte) x, (byte) y, dir, ARROW, true);
            cursors.addCursor(cursor);
        }
    }
}
