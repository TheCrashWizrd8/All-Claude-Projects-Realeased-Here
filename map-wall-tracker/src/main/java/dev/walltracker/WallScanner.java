package dev.walltracker;

import org.bukkit.Location;
import org.bukkit.Material;
import org.bukkit.block.Block;
import org.bukkit.block.BlockFace;
import org.bukkit.entity.ItemFrame;
import org.bukkit.inventory.ItemStack;
import org.bukkit.inventory.meta.MapMeta;
import org.bukkit.map.MapView;

import java.util.ArrayDeque;
import java.util.Deque;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashSet;
import java.util.Map;
import java.util.Set;

/** Finds every map on the same wall (or floor/ceiling) as a starting item frame. */
public final class WallScanner {

    /** Largest wall we'll walk, to stay safe on huge builds. */
    static final int MAX_FRAMES = 4096;
    private static final double SEARCH_RADIUS = 96.0;

    private WallScanner() {
    }

    /** Returns the map ID inside a frame, or -1 if it holds no map. */
    public static int mapIdIn(ItemFrame frame) {
        return mapIdOf(frame.getItem());
    }

    /** Returns the map ID of an item stack, or -1 if it is not a filled map. */
    public static int mapIdOf(ItemStack item) {
        if (item == null || item.getType() != Material.FILLED_MAP) {
            return -1;
        }
        if (!(item.getItemMeta() instanceof MapMeta meta) || !meta.hasMapView()) {
            return -1;
        }
        MapView view = meta.getMapView();
        return view == null ? -1 : view.getId();
    }

    /**
     * Walks outward from {@code start} through every touching item frame that
     * faces the same way and lies in the same plane, and returns the map IDs held
     * in them, in the order found.
     */
    public static Set<Integer> scanWall(ItemFrame start) {
        BlockFace facing = start.getFacing();
        Block origin = start.getLocation().getBlock();
        Location centre = origin.getLocation().add(0.5, 0.5, 0.5);

        // Index every frame nearby that faces the same way, by its block position.
        Map<Long, ItemFrame> byBlock = new HashMap<>();
        for (ItemFrame f : start.getWorld().getNearbyEntitiesByType(ItemFrame.class, centre, SEARCH_RADIUS)) {
            if (f.getFacing() != facing) {
                continue;
            }
            Block b = f.getLocation().getBlock();
            byBlock.put(key(b.getX(), b.getY(), b.getZ()), f);
        }

        int[][] steps = inPlaneSteps(facing);
        Set<Integer> ids = new LinkedHashSet<>();
        Set<Long> seen = new HashSet<>();
        Deque<int[]> queue = new ArrayDeque<>();
        queue.add(new int[] {origin.getX(), origin.getY(), origin.getZ()});
        seen.add(key(origin.getX(), origin.getY(), origin.getZ()));

        while (!queue.isEmpty() && seen.size() <= MAX_FRAMES) {
            int[] pos = queue.poll();
            ItemFrame frame = byBlock.get(key(pos[0], pos[1], pos[2]));
            if (frame == null) {
                continue;
            }
            int id = mapIdIn(frame);
            if (id >= 0) {
                ids.add(id);
            }
            for (int[] st : steps) {
                int nx = pos[0] + st[0];
                int ny = pos[1] + st[1];
                int nz = pos[2] + st[2];
                long k = key(nx, ny, nz);
                if (byBlock.containsKey(k) && seen.add(k)) {
                    queue.add(new int[] {nx, ny, nz});
                }
            }
        }
        return ids;
    }

    /** The four neighbour directions that stay in the wall's plane. */
    static int[][] inPlaneSteps(BlockFace facing) {
        return switch (facing) {
            case NORTH, SOUTH -> new int[][] {{1, 0, 0}, {-1, 0, 0}, {0, 1, 0}, {0, -1, 0}};
            case EAST, WEST -> new int[][] {{0, 0, 1}, {0, 0, -1}, {0, 1, 0}, {0, -1, 0}};
            default -> new int[][] {{1, 0, 0}, {-1, 0, 0}, {0, 0, 1}, {0, 0, -1}};
        };
    }

    private static long key(int x, int y, int z) {
        return ((long) (x & 0x3FFFFFF) << 38) | ((long) (z & 0x3FFFFFF) << 12) | (y & 0xFFF);
    }
}
