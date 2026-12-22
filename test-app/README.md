# Test App

<img src="Resources/AppIcon.png" alt="Test App icon: a glowing tap with ripples under a notch" width="128">

An iPhone app that checks what apps can do, one test at a time, and keeps a
pass/fail result for each. It is built with
[xtool](https://github.com/xtool-org/xtool), so it doesn't need a Mac.

## What it tests

- **Quick checks:** files, databases, Keychain, encryption, internet, reading
  text in pictures, the graphics chip and more. These run by themselves.
- **Touch and movement:** vibration, throwing, pinching, multi-touch, tilting,
  animation, drawing and screen rotation
- **Video, sound and camera:** video playback, streaming, recording, speech,
  photos, scanning, AR and the torch
- **Sensors and location:** motion, steps, proximity, maps, Bluetooth and Wi-Fi
- **Personal data:** Face ID, contacts, calendar, reminders and Health
- **Outside the app:** notifications, Live Activity, widgets, alternate icons,
  the icon menu, the notch and iPhone search
- **Other apps:** links, shared data, the share sheet, files, mail, web pages
  and printing. Some of these use [Test Buddy](../test-buddy/).

Everything stays on the iPhone. The online tests load a page or video from
Apple or Wikipedia. Speech to text may use Apple's servers if the iPhone can't
do it by itself.

## Links

- `testapp://tap?count=5` adds 5 taps
- `testapp://run` runs the quick checks

## Build it

You need Swift 6.4 or later, xtool, `usbmuxd`, `zip`, and an `Xcode.xip` from
Apple. Follow the
[xtool install guide](https://xtool.sh/documentation/xtooldocs/installation-linux),
then run `xtool setup` once. On Arch-based Linux, also install `libxml2-legacy`.

Build without a phone:

```bash
xtool dev build
```

Build, install and open on a connected iPhone (iOS 17 or later, with Developer
Mode on):

```bash
xtool dev run
```

Apps signed with a free Apple Account stop opening after 7 days. Run the command
again to renew.

## Project layout

| Path | What it holds |
|---|---|
| `Sources/TestApp/Core/TestCatalog.swift` | The list of tests. Add new ones here. |
| `Sources/TestApp/Core/AutomaticChecks.swift` | Checks that run by themselves |
| `Sources/TestApp/Pages` | Tests a person tries |
| `Sources/TestAppWidget` | The widgets and Live Activity |
| `Sources/TestAppShared` | Data used by the app and widgets |
| `Resources` | Icons and the test video |
| `xtool.yml`, `*.plist`, `*.entitlements` | App settings and permissions |

`Package.swift` passes `-u _main` to the linker for the widget. Keep it: without
it the widget's code is left out and the extension crashes on launch.

## License

Free to use, with credit to TheCrashWizrd8 for commercial use. See the
[license](../LICENSE).
