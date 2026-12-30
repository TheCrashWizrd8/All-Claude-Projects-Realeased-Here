# Vista build progress

Log of the overnight autonomous build. Newest entries at the bottom. Each entry has the UTC time, the milestone, what was done, how it was verified (command, CI run, artifact), and any cuts or open issues. The plan and time budget are in [PLAN.md](PLAN.md).

## 2026-12-30 14:30 UTC: Plan written (before M1)
- Wrote `docs/PLAN.md` with milestones M1 to M10, a 10-hour time budget, cut rules, and a "Facts checked" section covering the NDI SDK download, licensing, C API, ProPresenter NDI input, and Info.plist and local network privacy.
- Verified that `libNDI_for_Mac.pkg` (v6.4.0.2) downloads without a click-through. Its payload `libndi.dylib` is universal (x86_64 + arm64), has the install name `@rpath/libndi.dylib`, and is Developer ID signed by NewTek.
- State at start: `vista/` has a skeleton `Package.swift` and `VistaCore/{Params,Presets,Mixer}.swift`. Nothing committed yet.
- Next: M1 (VistaCore model plus VistaCheck on Linux).

## 14:22 UTC — M1 done
Core model in `Sources/VistaCore` (settings, 24 presets over 5 engines, mixer with morph/crossfade, cue list, audio analysis with auto range + beat/tempo, modulation matrix, show files, OSC/MIDI/web command parsing, whole-state VistaState). `swift run VistaCheck`: all 138 checks pass on Linux.

## 14:50 UTC — M5–M8 written (app, NDI, audio, remote, packaging)
- `Sources/Vista`: Engine (frame clock on its own `.userInteractive` queue, state behind a lock, UI refresh 15×/s, autosave), AudioHub (device IOProc capture with channel picking, ProPresenter process tap, demo beat; self-healing every 2 s), NDIOutput (dlopen'd runtime, frames released after send so a slow receiver never builds a backlog), RemoteControl (web panel, OSC/UDP, CoreMIDI + learn), views (top bar, preview, cue list + editor, presets with thumbnails, look sliders, audio sources with meters, Audio → Scene matrix, output & control), fullscreen output window, updater, `--snapshot`.
- CNDI: added `vista_ndi_loopback_test` (finder + receiver) so CI proves a local receiver gets 1080p frames, as ProPresenter would.
- Workflow: NDI SDK downloaded + cached at build time (never committed), render + NDI loopback checks, `build-app.sh` (libndi in Contents/Frameworks, kept with its publisher's signature; app ad-hoc signed without `--deep`), UI snapshots, DMG artifact, `vista-latest` release on main.
- Found by review before CI: `RenderLayer`/`FramePlan` lacked public inits (would have failed the render check), `Engine.init` used `core` before all properties were set, `[UInt8]` passed where `Data` was needed, MIDI packets read past their end.
- Docs: `vista/README.md` (install, ProPresenter setup, service controls, audio incl. Dante, OSC/MIDI reference, IT notes, troubleshooting), `THIRD-PARTY-NOTICES.md`, DMG `README-FIRST.txt`, root README row.

## 15:05 UTC — Art pass
- Preview tool bug: `render.js` took `--single=` as the time (NaN), which made singles look broken. Fixed.
- Mountains: face shading now comes from 2D spurs/gullies (no more vertical smears), snow reaches down gullies with rock ribs showing; storm preset no longer mixes snow into rain; fireflies only on warm-season nights (frozen lake gets snow). Contact sheet refreshed in `docs/preview-sheet.png`.
- Mac CI: first run sat in GitHub's macOS queue ~15 min with no runner; cancelled and re-pushed so one run covers everything.
