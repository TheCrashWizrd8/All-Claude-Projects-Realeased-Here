# Song Leveler

macOS app that sits between ProPresenter and a Midas M32 and levels backing tracks in real time, so every song arrives at the desk at about the same loudness. A separate failover watchdog takes over if the app ever fails.

**[Download SongLeveler.dmg](https://github.com/TheCrashWizrd8/All-Claude-Projects-Realeased-Here/releases/download/song-leveler-latest/SongLeveler.dmg)** — drag Song Leveler into `~/Applications`, then run once:

```bash
xattr -dr com.apple.quarantine ~/Applications/"Song Leveler.app"
```

After that, use **Settings → Updates → Check for updates**; it downloads the latest build and restarts the app.

## What's inside

| Part | What it does |
|---|---|
| `SongLeveler` | The leveler: BlackHole in, K-weighted loudness (BS.1770), slow stereo-linked gain rider, true-peak limiter, interface out. Starts in bypass. |
| `SongLevelerWatchdog` | Separate process with an **ON/OFF switch (off by default, fully inert when off)**. When on, it watches the app's heartbeat, takes over playback within 50 ms and switches the M32 to a backup pair over OSC. |
| Library scanner | Pre-measures the loudness of your song files (cached per file) so each song can start at the right gain. |

## Checks

```bash
swift run -c release LevelerCheck     # DSP: calibration, leveling, silence, peaks, bypass, NaN, ramps
swift run -c release WatchdogCheck    # OSC, detectors, fake M32, standby timing, OFF switch
swift run -c release LibraryCheck     # file loudness, gating, cache
./build-app.sh                        # builds the .app, .dmg, .zip and latest.json
```

## Not verified yet

Nothing here has run against a real M32, audio interface or ProPresenter. The M32 meter blob layout, multi-device clocking, and the ProPresenter API endpoint for "current cue" are the known open items.
