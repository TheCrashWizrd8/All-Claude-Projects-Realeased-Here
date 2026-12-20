package dev.walltracker;

/**
 * Pure maths for placing player cursors on a vanilla map. Kept free of Bukkit
 * types so it can be tested on its own.
 */
public final class CursorMath {

    private CursorMath() {
    }

    /**
     * Converts a world coordinate into a map cursor coordinate.
     *
     * A map is 128 pixels wide; each pixel covers {@code blocksPerPixel} blocks.
     * Cursor coordinates run from -128 to 127 (two cursor units per pixel), with 0
     * at the map's centre.
     *
     * @return the cursor coordinate, or {@link Integer#MIN_VALUE} if the position
     *         is not on this map. Each position belongs to exactly one tile of a
     *         seamless wall, so a player never shows on two tiles at once.
     */
    public static int toCursorCoord(double worldCoord, int mapCentre, int blocksPerPixel) {
        double pixels = (worldCoord - mapCentre) / blocksPerPixel;
        if (pixels < -64.0 || pixels >= 64.0) {
            return Integer.MIN_VALUE;
        }
        long c = Math.round(pixels * 2.0);
        if (c > 127) {
            c = 127;
        } else if (c < -128) {
            c = -128;
        }
        return (int) c;
    }

    /**
     * Converts a Minecraft yaw (0 = south, 90 = west, 180 = north, 270 = east) to
     * a map cursor direction (0-15, in 22.5 degree steps). Uses the same angle
     * convention vanilla uses for its own player markers.
     */
    public static byte toDirection(float yaw) {
        double y = yaw % 360.0;
        if (y < 0) {
            y += 360.0;
        }
        int step = (int) Math.floor(y / 22.5 + 0.5);
        return (byte) (step & 15);
    }
}
