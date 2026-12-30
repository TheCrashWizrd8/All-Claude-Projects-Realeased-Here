# Vista

Live, music-reactive backgrounds for church services. Vista draws moving scenes (a forest that sways with the band and changes season on cue, a mountain lake, peaks, skies, soft abstract light) and sends them to **ProPresenter over NDI®** as a live video background.

**[Download Vista.dmg](https://github.com/TheCrashWizrd8/All-Claude-Projects-Realeased-Here/releases/download/vista-latest/Vista.dmg)** · macOS 14 or later · Apple Silicon or Intel

- **One app.** No Xcode, Unreal, game launcher, virtual camera or audio driver. The NDI runtime is inside Vista.app.
- **24 built-in looks** across 5 scene engines: Forest (all four seasons, sunset, mist, fireflies, a stream), Lake, Mountains, Sky and Abstract light. Every setting can be changed live and saved as your own preset.
- **A cue list with GO.** Space bar, a phone, a Stream Deck (OSC) or a MIDI pad fires the next cue. Cues fade to a preset and/or change settings (for example "winter over 30 seconds") with smooth crossfades between scenes.
- **Listens to several audio sources at once:** any audio input (desk USB, interface, line in, mic, a Dante adapter) and ProPresenter's own playback. Bass, mids, treble, level and beats each drive whatever you choose in **Audio → Scene**.
- **Controls:** the operator window, a web remote for phones and tablets, OSC and MIDI.

## Install (once)

1. Download **Vista.dmg**, open it and drag **Vista** into **Applications**.
2. Vista isn't signed with an Apple Developer ID, so macOS blocks it the first time. In **Terminal** run:
   ```
   xattr -dr com.apple.quarantine /Applications/Vista.app
   ```
   (or right-click Vista → Open → Open). An IT department can approve `/Applications/Vista.app` as one exception.
3. Open Vista. Allow **Microphone** (to hear audio inputs) and **Local Network** (for NDI and the web remote) when macOS asks. If you add *ProPresenter playback* as a source, macOS also asks for **Screen & System Audio Recording**; that's only used to hear ProPresenter's sound.

Updates: **Output & Control → Updates → Check for updates.** Shows and presets are kept.

## Use it as a ProPresenter background

1. Leave Vista running (it can sit behind ProPresenter or on another Space).
2. In ProPresenter: **Settings → Inputs → Video Inputs → +**, turn on **Show sources running on the local machine**, and pick **Vista** (shown as *YOUR-MAC (Vista)*).
3. Use that video input as the background of a Look, on a Props/Media layer, or as a live video cue, as you would a camera.

Vista sends 1920×1080 at 30 fps by default (Output & Control can switch to 25, 50 or 60). The top bar shows **NDI "Vista" · 1 receiving** when ProPresenter is connected.

> NDI on the same Mac never touches the network cable, but macOS still asks for Local Network permission. Because Vista is ad-hoc signed, macOS may ask again after an update; click Allow.

## Running a service

| Do this | How |
|---|---|
| Next cue | **Space**, the green **GO** button, the web remote, OSC `/vista/go` or MIDI note 60 |
| Previous cue | **Shift-Space**, **Back**, `/vista/back`, MIDI note 59 |
| Fire any cue | Double-click it, tap it on the web remote, `/vista/cue 3`, MIDI program change |
| Fade to a preset | Click it in **Presets** (fades over the time in the top bar; right-click → *Cut to this*) |
| Change season | **Look → Season** buttons, the web remote, or a cue such as *Autumn over 20 s* |
| Black out | **B**, the Blackout button, `/vista/blackout` |
| Hold still | **F** (freeze), `/vista/freeze` |
| Calm it down | Lower **reactivity** (the waveform slider in the top bar) |

Build a set: pick a preset, adjust it under **Look**, then **Add → Cue from what's on screen**. Cues remember the scene and the settings. Save the show with **⌘S**; it also saves itself and comes back the next time Vista opens.

## Audio

Add sources under **Audio**. Each has its own meters, trim, silence level, beat sensitivity and an *Auto level* switch that adapts to quiet and loud services.

- **Desk or audio interface (USB):** choose the device, then the channels to listen to (for example `1, 2` or `17-18` for a matrix send). Vista only listens; the sound is not changed or passed on.
- **Dante:** use a Dante-to-USB adapter (such as an Audinate AVIO USB) or an audio interface with Dante built in. Either appears as a normal audio input with no driver, so there's nothing extra for IT to approve. Dante Virtual Soundcard also works, but it's a second app and driver to approve.
- **ProPresenter playback:** add *ProPresenter playback* to follow its videos and backing tracks directly. ProPresenter keeps playing normally.
- **Demo beat:** a built-in test signal so you can try things with no audio connected.

**Audio → Scene** links each sound feature to a scene setting. By default bass sways the trees, beats add a gentle pulse, level adds glow, treble adds sparkle and mids add wind. Each link has an amount (which can be negative), rise and fall times, and a choice of source or *Loudest source*.

## Remote control

**Web remote:** under Output & Control, turn on the web remote and open the address it shows (for example `http://192.168.1.20:8090/`) on any phone or tablet on the same network. It has GO and Back, season buttons, the cue list, presets, live sliders and a preview. There's no password, so keep it on the church's private network.

**OSC** (UDP port 8010 by default), for Bitfocus Companion, Stream Deck, QLab and lighting desks:

```
/vista/go                    /vista/back                 /vista/reset
/vista/cue 3                 /vista/preset "autumn-gold" 8      (name, id or number; optional seconds)
/vista/param/season 2 20     (Spring 0 · Summer 1 · Autumn 2 · Winter 3; over 20 s)
/vista/fader/wind 0.5        (0–1 of the setting's range, for faders)
/vista/blackout [0|1]        /vista/freeze [0|1]
/vista/reactivity 0.7        /vista/transition 6
```

Settings for `/vista/param/<name>` and `/vista/fader/<name>`: `season timeofday wind sway glow fog clouds precipitation particles rays hue saturation brightness speed density drift colora colorb pulse aurora water vignette`.

**MIDI:** any connected MIDI device. Defaults: note 60 = GO, 59 = Back, 62 = Blackout, program change *n* = cue *n+1*, CC 1 = reactivity. Change them, or press **Learn** and touch a key or fader.

**Fullscreen output (optional):** Output & Control can also show the picture fullscreen on a second display, a projector or a capture card.

## For IT

- One app bundle: `/Applications/Vista.app`. It runs as the logged-in user and needs no admin rights, kernel extension, system extension, virtual camera, audio driver or background service.
- Inside: the Vista executable (ad-hoc signed), and `Contents/Frameworks/libndi.dylib`, the NDI® runtime, unmodified and signed by its publisher (NewTek / Vizrt).
- Network: NDI uses mDNS (`_ndi._tcp`) and TCP to ProPresenter on the same Mac. Optional and off-able: the web remote (TCP 8090) and OSC (UDP 8010) on the local network. The only internet access is the update check, which reads `latest.json` from this GitHub repository's releases when someone clicks *Check for updates*.
- Permissions requested: Microphone (audio inputs), Local Network (NDI and remote), and optionally Screen & System Audio Recording (audio-only capture of ProPresenter's playback).
- Files: shows are stored in `~/Library/Application Support/Vista/`.
- Source code and build: everything is in this folder. The DMG is built by [GitHub Actions](../.github/workflows/vista.yml) on GitHub's Mac servers, which also run the automated checks.

## Troubleshooting

- **ProPresenter doesn't list Vista:** check the top bar says *NDI "Vista"*, turn on *Show sources running on the local machine*, and check System Settings → Privacy & Security → Local Network → Vista is on. Restart ProPresenter's video input if needed.
- **"NDI unavailable":** the NDI library is missing from the app; download the DMG again.
- **Meters don't move:** check the source's status line. For inputs: System Settings → Privacy & Security → Microphone → Vista. For ProPresenter playback: … → Screen & System Audio Recording → Vista, and ProPresenter must be playing.
- **fps below 30 in the top bar:** another app is using the graphics heavily. Vista renders once per frame at 1080p; an M4 has lots of headroom.

## How it's built

- `Sources/VistaCore`: the show model, presets, mixer, cues, audio analysis, modulation, show files and the OSC, MIDI and web command parser. It is plain Swift with no Apple frameworks, and `swift run VistaCheck` runs about 140 checks, on Linux too.
- `Shaders/scenes.vsl`: the five scene engines in one shader source. `tools/gen-shaders.py` turns it into Metal for the app and WebGL for a browser preview (`tools/preview`), so the scenes can be designed and checked without a Mac.
- `Sources/VistaRender`: the Metal renderer (two layers, then a crossfade composite into shared buffers for NDI). `swift run VistaRenderCheck out/` draws every preset to PNG and, with `--ndi`, proves a local NDI receiver gets the frames.
- `Sources/CNDI`: a small C bridge that loads the NDI runtime when the app starts.
- `Sources/Vista`: the app itself (SwiftUI). `Vista --snapshot <folder>` renders the UI offscreen for review.
- `build-app.sh`: builds `Vista.app`, the DMG and the updater files.

## Credits and licences

NDI® is a registered trademark of Vizrt NDI AB. Learn more at [ndi.video](https://ndi.video/). Vista is not affiliated with Vizrt or Renewed Vision (ProPresenter).

**NDI components:** the NDI® runtime inside Vista.app is not covered by this repository's licence. It is provided by Vizrt NDI AB under its own terms (no modification or reverse engineering, no warranty, export compliance), set out in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md). The library is downloaded from its publisher when the app is built and is never stored in this repository. Vista's own code is covered by this repository's [LICENSE](../LICENSE).
