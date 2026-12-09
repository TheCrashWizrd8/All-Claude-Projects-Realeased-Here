> **Update:** these three tests are now built into the app (Settings → Setup & tests). The command-line tools below still work and remain available for troubleshooting.

# Focusrite and capture feasibility spike (M0): run guide

Three small command-line probes answer the open questions in the brief before the rest is built on them.
Run them on the **playback Mac** (the one that will run ProPresenter), with the interface and M32 connected.

## Get them

Download `SongLevelerProbes.zip` from the [latest release](https://github.com/TheCrashWizrd8/All-Claude-Projects-Realeased-Here/releases/tag/song-leveler-latest), unzip it, then in Terminal:

```bash
cd ~/Downloads/SongLevelerProbes
xattr -dr com.apple.quarantine .
```

## Before you start: tell me these three things

1. Exact Focusrite model and firmware (e.g. Scarlett 18i8 3rd Gen).
2. macOS version of the playback Mac (`sw_vers`).
3. Why Focusrite Control can't be installed (no admin rights, IT policy, other).

## Test 1: where does each output pair actually arrive? (RouteProbe)

**Mute the M32 channels you are about to test, or make sure no one is listening on the PA.** Tones are quiet (-30 dBFS, capped at -12) and fade in and out.

```bash
./RouteProbe --list
./RouteProbe --device "Scarlett" --sequence
```

It plays 5 seconds on each output pair in turn (1-2, 3-4, 5-6, ...), each at a different pitch. For each pair write down which M32 channel meter moved, and whether anything else moved too.

**Pass:** pair 1-2 reaches the leveled pair, pair 3-4 reaches the backup pair, nothing else moves.
Then, with a signal on every analogue input of the interface, play pair 1-2 and 3-4 again: **nothing from the inputs may be audible** on those feeds.

**If it fails:** fix the routing once with Focusrite Control on any other computer, power-cycle the interface, and run this test again. If the routing is still correct, the app only needs to *check* routing, not change it.

## Test 2: can an app open the interface's control channel? (UsbProbe, read-only)

```bash
./UsbProbe
./UsbProbe --open
```

It lists each interface of the Focusrite and which macOS driver owns it. `--open` tries a normal (non-seizing) open of the vendor-specific interface and closes it again. It never sends a command or changes anything.

**Pass:** a vendor-specific (class 255) interface exists with no driver attached, and `OPEN: succeeded`.
Note: this only proves access from Terminal. The same open must be proven again from the signed app (hardened runtime, possibly the USB entitlement) before the routing panel is built.
Reading the routing table needs the Focusrite control protocol, which this probe deliberately does not speak.

## Test 3: process tap instead of BlackHole (TapProbe, macOS 14.2+)

First a safe run with a test tone, tap not muting:

```bash
./TapProbe --demo --output "Scarlett" --offset 0
```

macOS will ask to allow audio capture the first time. Allow it, rerun, and you should see `tap peak` levels around -20 dBFS and the tone on the chosen output pair.

Then the real tests with ProPresenter playing audio:

```bash
./TapProbe --list                                         # ProPresenter should show a *
./TapProbe --process ProPresenter --output "Scarlett" --offset 0 --mute
```

`--mute` silences ProPresenter's own output, so its audio goes only through the probe. Record:

| Check | Pass |
|---|---|
| Audio from ProPresenter arrives on the chosen pair | yes |
| Press Control-C | ProPresenter's own output returns immediately |
| `kill -9` the TapProbe process mid-song, 20 times | ProPresenter's audio returns to its own output each time; note how fast |
| Deny the audio-capture permission, run with `--mute` | The probe prints a DANGER line (app playing, tap silent). This failure silences the show, so the app must detect it |
| Sleep the Mac and wake it, or change the interface sample rate, while running | Audio recovers or fails visibly |
| IT-managed Mac | Audio capture permission can be granted |

## What I need back

For each test: pass or fail, the exact output of the probe, and anything odd. Results decide the routing panel (Test 1, 2) and whether process taps replace BlackHole (Test 3).
