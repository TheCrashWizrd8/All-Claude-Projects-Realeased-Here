# Vista build progress

Log of the overnight autonomous build. Newest entries at the bottom. Each entry has the UTC time, the milestone, what was done, how it was verified (command, CI run, artifact), and any cuts or open issues. The plan and time budget are in [PLAN.md](PLAN.md).

## 2026-12-30 14:30 UTC: Plan written (before M1)
- Wrote `docs/PLAN.md` with milestones M1 to M10, a 10-hour time budget, cut rules, and a "Facts checked" section covering the NDI SDK download, licensing, C API, ProPresenter NDI input, and Info.plist and local network privacy.
- Verified that `libNDI_for_Mac.pkg` (v6.4.0.2) downloads without a click-through. Its payload `libndi.dylib` is universal (x86_64 + arm64), has the install name `@rpath/libndi.dylib`, and is Developer ID signed by NewTek.
- State at start: `vista/` has a skeleton `Package.swift` and `VistaCore/{Params,Presets,Mixer}.swift`. Nothing committed yet.
- Next: M1 (VistaCore model plus VistaCheck on Linux).

## 14:22 UTC — M1 done
Core model in `Sources/VistaCore` (settings, 24 presets over 5 engines, mixer with morph/crossfade, cue list, audio analysis with auto range + beat/tempo, modulation matrix, show files, OSC/MIDI/web command parsing, whole-state VistaState). `swift run VistaCheck`: all 138 checks pass on Linux.
