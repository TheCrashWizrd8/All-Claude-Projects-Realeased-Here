package dev.walltracker;

import org.bukkit.map.MapCursor;

/** Settings read from config.yml. */
public record TrackerSettings(
        boolean showNames,
        boolean showSpectators,
        boolean hideInvisible,
        MapCursor.Type selfType,
        MapCursor.Type othersType) {

    /** Maps a friendly colour name to one of the four vanilla arrow cursors. */
    public static MapCursor.Type arrowFor(String colour, MapCursor.Type fallback) {
        if (colour == null) {
            return fallback;
        }
        return switch (colour.trim().toLowerCase(java.util.Locale.ROOT)) {
            case "white" -> MapCursor.Type.PLAYER;
            case "green" -> MapCursor.Type.FRAME;
            case "red" -> MapCursor.Type.RED_MARKER;
            case "blue" -> MapCursor.Type.BLUE_MARKER;
            default -> fallback;
        };
    }
}
