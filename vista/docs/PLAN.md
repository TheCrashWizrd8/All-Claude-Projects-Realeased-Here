# Vista build plan

Vista is a live, audio-reactive background generator for church services. It is one standalone macOS app. It draws
scenes on the GPU (Metal, no downloaded assets), reacts to several audio inputs at once, and sends 1920x1080 at 30 fps
over NDI® to ProPresenter 7 on the same iMac. An optional fullscreen output window is also available.

NDI® is a registered trademark of Vizrt NDI AB.

This file is the plan for the overnight autonomous build. Progress is logged in [PROGRESS.md](PROGRESS.md).

## Ground rules

- **Repo and branch:** the folder is `vista/` in TheCrashWizrd8/All-Claude-Projects-Realeased-Here, which is public.
  Work on `claude/vista`, then merge to `main` once CI is green. The release tag is `vista-latest`.
- **Mirror song-leveler/:** follow its patterns.
  - A Swift package with `swift run -c release <Name>Check` executables in place of XCTest.
  - `build-app.sh` builds the `.app`, `Vista.dmg`, `Vista.zip` and `latest.json`. The app is universal and ad-hoc
    signed.
  - The in-app `Updater` reads `.../releases/download/vista-latest/latest.json`, swaps the app atomically and relaunches.
  - The workflow is `.github/workflows/vista.yml`, triggered by path filters on `vista/**`. It runs on macos-15 with
    `setup-xcode latest-stable` and publishes the release only from `main`.
- **No Xcode on the user's Mac, no Developer ID.** Everything is built by GitHub Actions. IT approves one app.
  macOS shows the Gatekeeper warning on first launch. The documented fix is
  `xattr -dr com.apple.quarantine ~/Applications/Vista.app`.
- **Linux container:** the coder has no Metal, AppKit or Core Audio. Pure logic goes in `VistaCore` (Foundation only)
  and is checked on Linux with `swift run -c release VistaCheck` before every push. Anything Apple-only is verified in
  CI.
- **Seeing the renders:** CI runs `VistaRenderCheck`, which renders every preset to PNG. The workflow uploads the PNGs
  as the artifact `vista-renders`. The coder downloads them with `gh run download <id> -n vista-renders` and looks at
  them before calling a render milestone done.
- **Commit early, commit small.** Every milestone ends with a pushed commit and a green CI run on `claude/vista`.

## Targets (final shape)

| Target | Platform | Purpose |
|---|---|---|
| `VistaCore` | Linux + macOS | Scene params, engines registry metadata, presets, cue list, transitions/mixer maths, show file JSON, modulation matrix, audio feature DSP (FFT bands, onset), OSC parser, MIDI message mapping, web-panel API routing/JSON. No Apple frameworks. |
| `VistaCheck` | Linux + macOS | Offline checks for everything in VistaCore. Exits non-zero on failure. |
| `VistaRender` | macOS | Metal device, offscreen 1920x1080 BGRA render target, shader library (scene engines + crossfade), frame clock. |
| `VistaRenderCheck` | macOS (CI) | Renders each preset (and a transition midpoint) to `out/<preset>.png`, plus a contact sheet. Fails on blank, NaN or uniform frames. |
| `CNDI` | macOS | Vendored NDI headers (MIT-licensed, see Facts checked) plus a tiny `dlopen` loader shim. |
| `VistaAudio` | macOS | Core Audio input devices (several at once), ProPresenter process tap (14.2+, copied from song-leveler `AudioIO/ProcessTap.swift`), feeding VistaCore analysis. |
| `Vista` | macOS | SwiftUI operator app, output window, NDI sender, web server, MIDI, OSC, updater, `--snapshot` UI renders. |

## Milestones

Times are hours from the start. Each milestone lists its goal, its files and targets, and what "done" means.

### M1: Package skeleton, VistaCore model, Linux checks (0:00 to 1:00)
- **Goal:** the data model everything else hangs off.
- **Files:**
  - `Package.swift`, with conditional macOS targets as already started.
  - `Sources/VistaCore/{Params,Presets,Mixer,Engines,Show,Cue,Modulation}.swift`
  - `Sources/VistaCheck/main.swift`
- **Model:**
  - A `SceneParams` struct of named floats: `season` 0 to 4 (spring, summer, autumn, winter, wrapping back to
    spring), `timeOfDay` 0 to 24, `weather`, `wind`, `hue`/`mood`, `brightness`, `speed`, plus engine-specific
    params.
  - `EngineID` (forest, water, mountains, sky, abstract).
  - `Preset` (engine + params + name).
  - Param ranges and clamping, interpolation between two `SceneParams`, and Codable round-trip.
- **Done means:**
  - `swift build` and `swift run -c release VistaCheck` pass on Linux.
  - Checks cover clamping, the season wrap, lerp endpoints and midpoint, JSON round-trip equality, and that all preset
    names are unique and non-empty.
  - Committed and pushed to `claude/vista`.

### M2: Metal renderer, forest engine, render check in CI (1:00 to 2:30)
- **Goal:** prove the GPU path end to end before building more scenes.
- **Files:**
  - `Sources/VistaRender/{Renderer,Uniforms,ShaderSource}.swift` plus the shader source, compiled at runtime with
    `device.makeLibrary(source:)` so SwiftPM needs no `.metal` build step.
  - `Sources/VistaRenderCheck/main.swift`
  - `.github/workflows/vista.yml`, with a first version that runs VistaCheck and VistaRenderCheck and uploads the
    `vista-renders` artifact.
- **Shader approach:**
  - A full-screen triangle and one fragment shader per engine.
  - The uniform block mirrors `SceneParams`, with the layout checked by `MemoryLayout` asserts in VistaRenderCheck.
  - Value and simplex noise plus fbm for terrain, trees, sky and water.
  - Output in sRGB.
- **Done means:**
  - The CI job is green.
  - The artifact contains `forest-*.png` at exactly 1920x1080.
  - The check asserts that the pixel standard deviation is above a threshold and that there are no NaN or black frames.
  - Looking at the PNG, it is recognisably a forest: tree silhouettes or canopy against a sky with a visible horizon,
    and season 2 shows autumn colours.
  - The render time per frame is logged and is under 33 ms on the CI runner. If it is over, note it but don't block.

### M3: Remaining engines and about 20 presets (2:30 to 4:00)
- **Goal:** water/lake (reflection plus ripples), mountains (layered ridges, haze), sky/clouds (fbm clouds, sun or
  moon, stars at night) and abstract light (soft bokeh, light rays, gradient flow).
- **Presets:** about 20 in `Presets.swift`. Examples:
  - Spring Forest Morning, Autumn Forest Dusk, Winter Forest Snow
  - Still Lake Sunrise, Lake Night Moon, Summer Lake Breeze
  - Alpine Dawn, Misty Ridges, Winter Peaks
  - Golden Clouds, Storm Front, Starry Night, Blue Hour
  - Worship Glow (warm), Deep Ocean Light, Easter Morning, Advent Purple, Christmas Gold, Pentecost Fire, Calm Grey
- **Done means:**
  - `vista-renders` has one PNG per preset plus `contact-sheet.png`.
  - Every preset passes the automated non-blank, non-uniform check.
  - In the contact sheet, each engine is identifiable at a glance, night presets are dark with stars or moon, and
    winter presets show snow or white tones.
  - Text on slides would stay readable: the mean luminance of the centre third is not glaring (check it is below about
    0.75).
- **Cut rule:** if you are behind at 4:00, ship 3 engines with about 12 presets and move on. More can be added later.

### M4: Cues, transitions, show files (4:00 to 4:45)
- **Goal:** a cue list of `Cue(preset or param snapshot, transition: crossfade or cut, duration)`, GO and BACK, and a
  live param override layer.
- **Transitions:** a crossfade renders both scenes and mixes them in a shader. A param morph (lerping params within the
  same engine) is a cheaper second option.
- **Show file:** `.vistashow` JSON containing presets, the cue list, the modulation matrix and audio source
  assignments, with a version field and tolerant decoding.
- **Done means:**
  - VistaCheck covers GO and BACK at the ends of the list, transition progress over time with a fake clock, a mid-fade
    GO (the new fade starts from the current mix), and that a show round-trips and an old or unknown field still
    decodes.
  - VistaRenderCheck writes `transition-mid.png`, and it is a visible blend of two engines.

### M5: Audio inputs, process tap, analysis, modulation matrix (4:45 to 6:00)
- **Goal:** several simultaneous sources.
  - Any Core Audio input device (USB interface, line-in, built-in mic, or Dante via an AVIO USB adapter, which appears
    as a normal input), each with selectable channels.
  - ProPresenter playback through the process tap. Reuse song-leveler's `AudioProcesses` and the non-muting tap code.
    Require macOS 14.2 at runtime and hide the option on older versions.
- **Analysis (VistaCore, pure Swift):** per source, RMS level, bass/mid/treble from an FFT (or a biquad band split),
  spectral-flux onset and a beat flag with a smoothed envelope.
- **Modulation matrix:** rows of `(source, feature) -> (param, amount, smoothing attack/release, curve)`, summed and
  clamped on top of the base or cue params.
- **Done means:**
  - VistaCheck feeds synthetic signals and asserts:
    - a 60 Hz sine registers as bass and not treble;
    - an 8 kHz tone registers as treble;
    - a click train at 120 BPM produces an onset within one hop of each click;
    - silence gives level about 0;
    - the matrix output is clamped, and smoothing reaches 63% in about one time constant.
  - The macOS build compiles VistaAudio in CI.
  - The real devices can only be verified on the iMac. List that in the README under "Not verified yet".

### M6: NDI output (6:00 to 6:45)
- **Goal:** a sender named "Vista" sending 1920x1080, 30000/1000, progressive, BGRA.
  - Use `NDIlib_send_send_video_async_v2` with double-buffered frames read back from a Metal shared or managed
    texture.
  - `clock_video = true`.
  - Load `libndi.dylib` with `dlopen`, first from `Vista.app/Contents/Frameworks/`, then from `/usr/local/lib/`.
    Resolve `NDIlib_v6_load`, or the individual symbols.
  - If the library is missing, show a clear message and keep running with the output window only.
- **CI:**
  - `build-app.sh` downloads `https://downloads.ndi.tv/SDK/NDI_SDK_Mac/libNDI_for_Mac.pkg` (4.8 MB), runs
    `pkgutil --expand-full`, and copies `libNDIComponent.pkg/Payload/libndi.dylib` and `libndi_licenses.txt` into
    `Contents/Frameworks/`.
  - Do **not** commit the dylib to git.
  - Do not re-sign the dylib, because it already carries NewTek's Developer ID signature. Sign the app ad-hoc without
    `--deep`.
- **Done means:**
  - In CI, a `VistaNDICheck` step (or a `Vista --ndi-selftest` mode) loads the bundled dylib, gets
    `NDIlib_initialize() == true` and creates a sender. It sends 30 frames and destroys the sender. It also runs an
    NDI finder (`NDIlib_find_*`) in-process and confirms that a source named `... (Vista)` is visible, if loopback
    discovery works on the runner. If it doesn't, log it and treat that part as unconfirmed.
  - `lipo -info` shows the dylib is x86_64 + arm64.
  - The struct layout asserts pass: `MemoryLayout<NDIlib_video_frame_v2_t>.size` matches the C `sizeof`, which is 72
    on 64-bit (verify in CI).

### M7: Operator UI (6:45 to 8:00)
- **Goal:** a SwiftUI main window with these parts:
  - preview of the program output, and of the next cue if time allows;
  - preset grid with thumbnails rendered at startup;
  - cue list with a large GO, BACK and fade-time field;
  - live param sliders for the current engine;
  - modulation matrix table;
  - audio sources panel with per-source meters (level, bass, mid, treble, beat);
  - output panel (NDI on/off and name, fullscreen window on a chosen display);
  - Settings, including Updates;
  - an About box with the NDI trademark line and a link to https://ndi.video/.
  - Keyboard shortcuts: space for GO, backspace for BACK.
- **Done means:**
  - `Vista --snapshot <dir>` writes main-window PNGs in light and dark, and the CI artifact `vista-snapshots` contains
    them.
  - The coder inspects them: nothing clipped, all panels visible at 1440x900.

### M8: Web panel, MIDI, OSC (8:00 to 8:45), nice-to-have
- **Web panel:** an HTTP server on port 8686, using Network.framework `NWListener`. It serves one HTML page: preset
  grid, GO and BACK, current cue and a master intensity control. A JSON API (`GET /api/state`, `POST /api/go`, `POST /api/back`,
  `POST /api/preset/{id}`). Routing and JSON live in VistaCore so they can be tested on Linux. It is off by default.
- **OSC:** UDP on port 8687. `/vista/go`, `/vista/back`, `/vista/preset <int|string>`, `/vista/param <name> <float>`.
  The parser is in VistaCore and can reuse song-leveler `WatchdogKit/OSC.swift` ideas.
- **MIDI:** CoreMIDI, listening on all sources, with learnable note and CC mapping for GO, BACK, presets and params.
  The mapping logic is in VistaCore.
- **Done means:** VistaCheck parses golden OSC packets, routes HTTP requests to the right actions, and maps MIDI
  note-on and CC messages to actions.
- **Cut rule:** if you are past 8:30, ship OSC only, plus the web panel if it's already started. Leave MIDI for a
  follow-up.

### M9: Packaging, updater, workflow, docs (8:45 to 9:30)
- **Files:**
  - `build-app.sh`, a copy of song-leveler's with these changes:
    - `com.vista.app`, Vista.app, Vista.dmg, Vista.zip;
    - `latest.json` pointing at `vista-latest`;
    - the NDI dylib bundled;
    - `LSMinimumSystemVersion` 14.0.
  - `Sources/Vista/Updater.swift`, a copy of song-leveler's with the names changed.
  - `.github/workflows/vista.yml`, the final version: checks, then renders, then the build, `lipo` and `codesign -dv`,
    then the DMG artifact, then release on main.
  - `README.md` for Vista.
  - A new row in the root `README.md`.
  - `docs/USER-GUIDE.md`, covering:
    - install and quarantine;
    - the first-run Local Network prompt (click Allow);
    - audio permissions (microphone, and system audio recording for the tap);
    - ProPresenter setup: Settings, then Inputs, then Video Inputs, then +, then pick "Vista" as the NDI source. Turn
      on NDI Input Discovery's "Show Sources running on the local machine". Then trigger it from the Media Bin's video
      input playlist or a Video Input action, and keep slides' backgrounds off so text sits over Vista;
    - the Dante options (AVIO USB adapter, which is recommended, or Dante Virtual Soundcard);
    - OSC, MIDI and web.
  - `docs/IT-NOTES.md`, covering:
    - one app, ad-hoc signed, no installer, no driver, no system extension, no admin rights;
    - it bundles libndi.dylib (signed by NewTek);
    - its network use is NDI (mDNS plus TCP/UDP), optional web on port 8686 and OSC on port 8687;
    - the permissions it asks for: Local Network, Microphone, System Audio Recording.
- **Info.plist:**
  - `NSMicrophoneUsageDescription`
  - `NSAudioCaptureUsageDescription`
  - `NSLocalNetworkUsageDescription`
  - `NSBonjourServices` = `["_ndi._tcp"]`
- **Done means:**
  - The workflow is green on `claude/vista`.
  - The `Vista-dmg` artifact exists.
  - `lipo -info` shows universal.
  - `codesign -dv` shows an ad-hoc signature.
  - `plutil -lint` on Info.plist passes.
  - `latest.json` parses.

### M10: Final review, merge, release check (9:30 to 10:00)
- Re-read the diff against this plan.
- Run `VistaCheck` on Linux one final time.
- Merge `claude/vista` into `main` (fast-forward or merge commit) and push.
- Watch the main run.
- **Done means:**
  - The `vista-latest` release exists with `Vista.dmg`, `Vista.zip` and `latest.json`.
  - `curl -sL .../vista-latest/latest.json` returns a build number.
  - The README download link resolves with HTTP 200.
  - PROGRESS.md has its final entry, listing what is unverified and only checkable on the iMac (real audio devices,
    ProPresenter receiving NDI, real-time performance on the M4).

## Time budget and cut rules

| Block | Budget | Running total |
|---|---|---|
| M1 | 1:00 | 1:00 |
| M2 | 1:30 | 2:30 |
| M3 | 1:30 | 4:00 |
| M4 | 0:45 | 4:45 |
| M5 | 1:15 | 6:00 |
| M6 | 0:45 | 6:45 |
| M7 | 1:15 | 8:00 |
| M8 | 0:45 | 8:45 |
| M9 | 0:45 | 9:30 |
| M10 | 0:30 | 10:00 |

- **Checkpoint rule:** at each milestone boundary, compare the clock with the running total. If you are more than 30
  minutes behind, apply the next cut from the list below before starting the next milestone.
- **Stuck rule:** do not spend more than 30 minutes on one CI failure. Simplify the feature, or disable it behind a
  flag, and note it in PROGRESS.md.
- **CI loop:** batch changes, because each macOS run takes minutes. Always run Linux checks first.

**Essential (the app is not done without these):**
1. Metal rendering of at least 3 engines and at least 12 presets, verified by PNG.
2. NDI output at 1080p30 that ProPresenter can pick up.
3. Preset grid, cue list with GO and crossfade, and live sliders.
4. At least one audio input device, with level, bass, mid, treble and onset driving a modulation matrix.
5. Show file save and load.
6. Packaging, DMG, release, updater, README and user/IT docs.

**Nice-to-have (cut in this order, last first):**
1. MIDI.
2. The web control panel.
3. OSC.
4. The fullscreen output window. NDI is the primary output, so this can go.
5. The next-cue preview and preset thumbnails. Use plain colour tiles instead.
6. The ProPresenter process tap. Normal inputs cover the need, and the tap comes from song-leveler, so it is cheap if
   time allows.
7. Presets 13 to 20 and engines 4 and 5.

## Facts checked

These were checked on 2026-12-30.

### 1. NDI SDK download for CI: confirmed
- **Runtime redistributable (use this):** `https://downloads.ndi.tv/SDK/NDI_SDK_Mac/libNDI_for_Mac.pkg`
  - The short link `http://ndi.link/NDIRedistV6Apple` redirects here. The Homebrew cask `libndi` uses the same URL.
  - About 4.8 MB, version 6.4.0.2 (Last-Modified 2026-11-18).
  - It has no click-through, so plain `curl -L` works.
  - The package is identifier `com.newtek.libndi`, with install location `/usr/local/lib` and
    `hostArchitectures="arm64,x86_64"`.
  - The payload is 3 entries: `./`, `./libndi.dylib` and `./libndi_licenses.txt`. After
    `pkgutil --expand-full libNDI_for_Mac.pkg x`, the files are at `x/libNDIComponent.pkg/Payload/libndi.dylib` and
    `x/libNDIComponent.pkg/Payload/libndi_licenses.txt`. The structure was verified by unpacking it here. The
    `pkgutil` path follows from that structure and was not run on a Mac.
- **The dylib:**
  - It is a **Mach-O universal binary (x86_64 + arm64)**, about 30.5 MB.
  - Its install name is `@rpath/libndi.dylib`.
  - It is signed "Developer ID Application: NewTek, Inc. (W8U66ET244)".
- **Full SDK:** `https://downloads.ndi.tv/SDK/NDI_SDK_Mac/Install_NDI_SDK_v6_Apple.pkg` responds with HTTP 200 and is
  about 469 MB. Vista does not need it, and its internal layout is **unconfirmed**. The headers are identical across
  platforms (`Processing.NDI.Lib.h` has the `__APPLE__` branch), so take them from the Linux SDK
  `https://downloads.ndi.tv/SDK/NDI_SDK_Linux/Install_NDI_SDK_v6_Linux.tar.gz` (67 MB, a self-extracting `.sh` inside
  the tarball). Either vendor the needed headers into `Sources/CNDI/include`, or hand-declare the few structs.
- **Sources:**
  - <https://ndi.video/download-ndi-sdk/>
  - <https://github.com/Homebrew/homebrew-cask/blob/master/Casks/l/libndi.rb>
  - <https://github.com/obs-ndi/obs-ndi/wiki/1.-Installation>

### 2. NDI licensing: confirmed, with a caveat
These terms come from the NDI SDK Documentation v6.4 §3 "Licensing" and §4 "Software Distribution", and the SDK EULA
in the SDK.

- **Headers** (`include/*.h`) "may be distributed with open-source projects under the terms of the MIT license". Open
  source projects "have the right to include the header files ... used with dynamic loading of the NDI libraries".
  Each header carries an MIT notice for that file only. Vendoring the headers in this public repo is OK. Keep their
  notice.
- **Binaries:** these "may be distributed within your application if your EULA terms cover the specific requirements of
  the NDI SDK EULA". The redistributable may also be distributed, kept reasonably up to date. Ship
  `libndi_licenses.txt` beside the dylib. The docs ask that it be kept in the app's own folder, not installed system
  wide.
- **Required in the app and docs:**
  - A link to **https://ndi.video/** near every place NDI is used or selected (the output panel), on the website/README,
    and in the documentation.
  - Write "NDI®" with ® on first use. Include the statement **"NDI® is a registered trademark of Vizrt NDI AB"** near
    the first use, or as a footnote, and **in the About box**.
  - Don't use "NDI" in the product name.
  - Don't redistribute the NDI Tools. Linking to https://ndi.video/tools/ is fine.
- **Caveat for a public open-source app:** EULA §3d requires that any distribution of the product be under a license
  that does several things for the NDI parts:
  - prohibits modifying or reverse-engineering the NDI SDK and libraries;
  - disclaims NDI warranties and liability;
  - covers export compliance;
  - includes NDI's copyright notice.

  The repo LICENSE is a custom free-use license. Add an "NDI components" section to `vista/README.md` and a
  `vista/THIRD-PARTY-NOTICES.md` that state these terms for the bundled libndi. The repo LICENSE then covers only
  Vista's own code, and the dylib (not in git, only in the release) stays under the NDI terms.
- **Not legal advice.** Flag this to the user. EULA §2b also says the product must keep using a current SDK, so update
  the redist pkg periodically. Because CI downloads it fresh every build, this happens automatically.
- **Sources:**
  - NDI SDK Documentation (PDF in SDK), §3 and §4
  - <http://ndi.link/ndisdk_license>
  - <https://docs.ndi.video/all/developing-with-ndi/sdk/licensing> (online copy, **not fetched**)

### 3. NDI C API (from v6.4.0.2 headers): confirmed
```c
typedef struct NDIlib_send_create_t {
    const char* p_ndi_name;   // UTF-8
    const char* p_groups;     // NULL = default
    bool clock_video, clock_audio;
} NDIlib_send_create_t;

typedef struct NDIlib_video_frame_v2_t {
    int xres, yres;
    NDIlib_FourCC_video_type_e FourCC;      // 32-bit enum
    int frame_rate_N, frame_rate_D;         // 30000, 1000 for 30p
    float picture_aspect_ratio;             // 16.0f/9.0f (0 = square pixels)
    NDIlib_frame_format_type_e frame_format_type;
    int64_t timecode;                       // NDIlib_send_timecode_synthesize
    uint8_t* p_data;
    union { int line_stride_in_bytes; int data_size_in_bytes; }; // 1920*4 for BGRA
    const char* p_metadata;                 // NULL
    int64_t timestamp;                      // 0
} NDIlib_video_frame_v2_t;
```
- **Functions:**
  - `bool NDIlib_initialize(void)`
  - `void NDIlib_destroy(void)`
  - `bool NDIlib_is_supported_CPU(void)`
  - `const char* NDIlib_version(void)`
  - `NDIlib_send_instance_t NDIlib_send_create(const NDIlib_send_create_t*)`
  - `void NDIlib_send_send_video_v2(inst, const NDIlib_video_frame_v2_t*)`
  - `void NDIlib_send_send_video_async_v2(inst, const NDIlib_video_frame_v2_t*)`
  - `void NDIlib_send_destroy(inst)`
  - `int NDIlib_send_get_no_connections(inst, uint32_t timeout_ms)`
  - Dynamic loading: `const NDIlib_v6* NDIlib_v6_load(void)`
- **Async behaviour:** with `_async_v2`, the buffer must stay valid until the next send call, a send with NULL, or
  destroy. So use 2 or more alternating buffers.
- **FourCC:**
  - `NDI_LIB_FOURCC(a,b,c,d) = a | b<<8 | c<<16 | d<<24`.
  - BGRA is `'B','G','R','A'`, which is **0x41524742**. BGRX is 0x58524742.
- **Frame format:** `NDIlib_frame_format_type_progressive = 1`. Interleaved is 0, field_0 is 2 and field_1 is 3.
- **Timecode:** `NDIlib_send_timecode_synthesize = INT64_MAX`, declared `static const int64_t` (not a macro, so Swift
  won't import it automatically; define it as `Int64.max`).
- **Library names:** on Apple, `NDILIB_LIBRARY_NAME "libndi.dylib"` and `NDILIB_REDIST_URL "http://ndi.link/NDIRedistV6Apple"`.
  The docs say that on macOS the redistributable installs to `/usr/local/lib`.
- **Struct size:** `sizeof(NDIlib_video_frame_v2_t)` is expected to be 72 bytes on LP64. That figure is derived, not
  measured, so assert it in CI.
- **Source:** NDI SDK v6.4.0.2 headers `Processing.NDI.Send.h`, `Processing.NDI.structs.h`, `Processing.NDI.Lib.h` and
  `Processing.NDI.DynamicLoad.h`.

### 4. ProPresenter 7 NDI input: confirmed. Minimum version unconfirmed
- Video inputs are added under **ProPresenter > Settings > Inputs > Video Inputs > +**. Pick the source in the Device
  dropdown. Supported input types include USB capture, SDI, **NDI sources** and Syphon (macOS only).
- To use the input on screen, any of these works:
  - trigger it from the **Video Input playlist in the Media Bin**;
  - add a **Video Input action** to a slide or macro;
  - add a **Video Input element** in the Slide Editor.
- Slides layer over live video. Turn off the slide Background so text sits on top.
- **Same machine:** the Inputs tab has **NDI Input Discovery** with a toggle, **"Show Sources running on the local
  machine"**. It must be ON, or Vista won't appear.
- **Minimum version: unconfirmed.** The support articles don't say. Video inputs date from 7.0. NDI Input Discovery is
  a later 7.x addition. Tell the user to be on a current 7.x build.
- **Not in spec but worth noting:** ProPresenter also accepts **Syphon** (same machine, GPU texture sharing, no network
  or permission prompt). It would be a good fallback output later. Keep NDI as primary, as the user asked.
- **Sources:**
  - <https://support.renewedvision.com/hc/en-us/articles/360053482973> (Setting Up A Video Input in ProPresenter)
  - <https://support.renewedvision.com/hc/en-us/articles/32161719466643-NDI-Input-Discovery>
  - <https://renewedvision.com/blog/?p=891>

### 5. Info.plist and local network privacy: confirmed, with a caveat
- Local network privacy applies to macOS apps from **macOS 15**.
- Bonjour registering, browsing and resolving, multicast, and outgoing TCP or unicast UDP to LAN addresses all require
  the Local Network privilege. Accepting incoming TCP does not. Command-line tools run from Terminal and launchd
  daemons are exempt. This is why CI and Terminal tests won't show the prompt, but the app will.
- **Add these keys:**
  - `NSLocalNetworkUsageDescription`, for example "Vista sends its picture to ProPresenter over NDI and can be
    controlled from your local network."
  - `NSBonjourServices` = `_ndi._tcp`. The NDI docs specify `_ndi._tcp.` for Apple platforms (written for iOS).
    NDI uses its own mDNS client, but listing it is harmless and recommended.
  - If the web panel advertises over Bonjour, also add `_http._tcp`. Plan: don't advertise.
  - The multicast entitlement is not required on macOS.
- **Caveat:** TN3179 says local network privacy tracks identity by code signature, and "ad hoc signed code" is not
  reliably tracked. Sign with an Apple-issued identity to be reliable. With ad-hoc signing, each update may re-prompt,
  or in the worst case silently lose the grant. Document this in the user guide and IT notes: re-allow in System
  Settings > Privacy & Security > Local Network. Same-machine NDI still needs mDNS (multicast), so the prompt matters
  even though ProPresenter is local.
- **Sources:**
  - <https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy>
  - NDI SDK Documentation §12, Apple platforms

### Conflicts with the spec
- **None blocking.**
- **Local Network permission and ad-hoc signing:** this may make the permission flaky across updates. This is a known
  risk without a Developer ID. Mitigate it in the docs, and consider Syphon later as a permission-free local path.
- **Public repo and the NDI EULA:** distribution needs NDI-specific license terms (§3d) in the docs and release. Keep
  `libndi.dylib` out of git and fetch it in CI.
- **Process tap:** it needs macOS 14.2+. `LSMinimumSystemVersion` 14.0 is fine as long as there is a runtime check.
