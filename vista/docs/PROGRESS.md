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

## 15:20 UTC — First full Mac build green (run 52775927661)
- GitHub Actions had a declared incident ("delays in runner group updates"); the job queued ~25 min, then ran in ~3 min.
- Everything compiled first time on Xcode 26.3. All 24 presets rendered by Metal (`docs/metal-renders.png`) match the WebGL designs.
- **NDI end to end:** a local NDI receiver found "Vista Check", received 1920×1080, mean brightness 90 vs 92 sent. NDI 6.4.0.2, universal, keeps NDI's signature (team W8U66ET244). App universal, ad-hoc signed, `codesign --verify` passes.
- Snapshots of the real app (dark + light) checked: presets with Metal thumbnails, cue list, Audio with live demo-beat meters, Audio → Scene with live route meters, Output & Control with the web remote's URL. 29–30 fps on the CI VM; 1080p crossfade frame 36.5 ms on the paravirtual GPU.
- Fixed after review: snapshot windows grew to content height; in-between seasons now read "Early summer"; coarse blossom patches looked like camouflage at 1080p; Swift 6 concurrency warnings.

## 15:21 UTC — Hourly check-in
- M1–M9 done; M10 (final run → merge to main → release check) waiting on run 52776824127, queued for a macOS runner (GitHub Actions incident still open).

## 16:45 UTC — Release blocked by GitHub Mac capacity
- Merged to main (fast-forward, 326455c). The main release run was cancelled 5 times, each after 15 min: "The job was not acquired by Runner of type hosted even after multiple attempts … capacity constraints … macOS arm64". Branch runs of the same commit succeeded when they happened to get a Mac.
- Workaround: every build now keeps Vista.zip and latest.json with the DMG, so the release can be published from whichever run gets a Mac first. The automatic release step on main is unchanged.

## 17:10 UTC — Done: released
- Main run 52794376850 got a Mac on a re-run and passed every step (logic, Metal renders, NDI loopback, build, snapshots).
- `vista-latest` is live: Vista.dmg (9.1 MB), Vista.zip, latest.json (version 1.14). Public download links checked.
- Left for the real iMac: ProPresenter picking up "Vista" as an NDI video input, macOS permission prompts (Local Network, mic, audio capture), and performance on the M4.
