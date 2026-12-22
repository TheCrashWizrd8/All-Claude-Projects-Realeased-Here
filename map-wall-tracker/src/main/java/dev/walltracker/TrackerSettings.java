package dev.walltracker;

/** Settings read from config.yml. */
public record TrackerSettings(
        boolean showNames,
        boolean showSpectators,
        boolean hideInvisible) {
}
