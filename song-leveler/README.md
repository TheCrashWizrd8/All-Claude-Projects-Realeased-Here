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
| ProPresenter link | Read-only. Follows ProPresenter's network API (7.9+); when a song starts it applies that file's pre-measured gain at once. If the link or the file is unknown, the live leveler does the work and audio is never interrupted. |

## Feasibility probes

`SongLevelerProbes.zip` in the release holds three small tools (tone per output pair, read-only USB look, process-tap test) for the Focusrite and capture spike. See [docs/spike.md](docs/spike.md).

## Reviewing the UI without a screen

Both apps accept `--snapshot <folder>`: they render their windows (light and dark) to PNG files and quit.

```bash
SongLeveler --snapshot /tmp/shots
SongLevelerWatchdog --snapshot /tmp/shots
```

## Checks

```bash
swift run -c release LevelerCheck     # DSP: calibration, leveling, silence, peaks, bypass, NaN, ramps
swift run -c release WatchdogCheck    # OSC, detectors, fake M32, standby timing, OFF switch
swift run -c release LibraryCheck     # file loudness, gating, cache
swift run -c release ProPresenterCheck # API stream parsing, cue tracking, name matching, fake-server link
./build-app.sh                        # builds the .app, .dmg, .zip and latest.json
```

## Not verified yet

Nothing here has run against a real M32, audio interface or ProPresenter. The M32 meter blob layout, multi-device clocking, and whether your ProPresenter version reports the file's path (otherwise songs are matched by name) are the known open items. With *Follow ProPresenter* on, the first messages it sends are written to `~/Library/Logs/SongLeveler/app.log` so this can be confirmed on the real machine.
