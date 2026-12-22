# Map Wall Tracker

A Paper 26.3 plugin that draws live, rotating player arrows on a wall of maps in item frames. It only adds the arrows, so a separate terrain plugin (such as LiveMaps) keeps drawing the map itself.

**[Download MapWallTracker.jar](https://github.com/TheCrashWizrd8/All-Claude-Projects-Realeased-Here/releases/download/map-wall-tracker-latest/MapWallTracker.jar)**

## Setup

1. In `config/paper-world-defaults.yml`, set:
   ```yaml
   maps:
     item-frame-cursor-limit: 0          # hides the green item-frame markers
     item-frame-cursor-update-interval: 1 # arrows refresh ~4 times a second (default 10)
   ```
2. Put `MapWallTracker.jar` in the server's `plugins` folder and restart.
3. Look at any map on the wall and run `/walltracker addwall`.

## Commands (any player, alias `/mwt`)

| Command | What it does |
|---|---|
| `/walltracker addwall` | Track every map on the wall you're looking at |
| `/walltracker add` | Track the map you're looking at or holding |
| `/walltracker removewall` / `remove` | Stop tracking |
| `/walltracker list` | Show tracked map IDs |
| `/walltracker reload` | Reload `config.yml` |

## Config (`plugins/MapWallTracker/config.yml`)

- `show-names` – name next to each arrow (default on)
- `show-spectators`, `hide-invisible`

Every arrow is green: Minecraft hides the white, red and blue arrows on maps in item frames, so the green one is the only arrow that shows on a wall. Each player shows only on the tile they're standing over. The plugin re-attaches its arrows every 5 seconds in case another plugin resets the maps.

## Building

`mvn package` with Java 25. GitHub Actions builds it and publishes the release above on every change to this folder.
