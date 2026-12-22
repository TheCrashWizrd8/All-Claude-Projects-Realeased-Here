# Test App

<img src="Resources/AppIcon.png" alt="Test App icon: a glowing tap with ripples under a notch" width="128">

A small iOS app for checking that features work on a real iPhone. It is built
with [xtool](https://github.com/xtool-org/xtool), so it doesn't need a Mac.

## What it tests

- **Tap counter:** touch, vibration and saved data
- **Widget:** Day Progress, for the Home Screen and Lock Screen
- **Live Activity:** a 5-minute countdown with the tap count
- **Notch panel:** drops out of the notch while the app is open
- **Notifications:** a local notification after 5 seconds
- **Shortcuts:** opening `testapp://tap?count=5` adds 5 taps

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
| `Sources/TestApp` | The app |
| `Sources/TestAppWidget` | The widget and Live Activity |
| `Sources/TestAppShared` | Live Activity data used by both |
| `Resources/AppIcon.png` | The app icon |
| `xtool.yml` | Bundle ID and extension settings |
| `*-Info.plist` | App and widget settings |

`Package.swift` passes `-u _main` to the linker for the widget. Keep it: without
it the widget's code is left out and the extension crashes on launch.

## License

Free to use, with credit to TheCrashWizrd8 for commercial use. See the
[license](../LICENSE).
