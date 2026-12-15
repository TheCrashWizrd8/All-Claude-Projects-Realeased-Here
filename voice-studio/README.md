# Voice Studio (macOS, Linux, web)

Listens to your microphone live and:

- **Cleans the audio up**: noise suppression and echo cancel, an adaptive noise gate, a rumble filter and a voice leveler.
- **Captions it**: live captions (macOS speech recognition in the Mac app, the browser's speech recognition on Linux and the web).
- **Separates the voices**: detects who is speaking (up to 6), labels each caption by speaker, and lets you **Mute** or **Solo** any voice.

Nothing is uploaded by the app (live captions in Chrome and Edge use the browser's own speech service). Record the cleaned audio or save the transcript from the top bar.

## Mac
**[Download VoiceStudio.dmg](https://github.com/TheCrashWizrd8/All-Claude-Projects-Realeased-Here/releases/download/voice-studio-latest/VoiceStudio.dmg)**
After dragging it into `~/Applications`, run:
`xattr -dr com.apple.quarantine ~/Applications/"Voice Studio.app"`
Then allow **Microphone** and **Speech Recognition** when macOS asks. Later updates install from inside the app.

## Linux
- **Debian / Ubuntu:** [Download VoiceStudio-linux.deb](https://github.com/TheCrashWizrd8/All-Claude-Projects-Realeased-Here/releases/download/voice-studio-latest/VoiceStudio-linux.deb), then `sudo apt install ./VoiceStudio-linux.deb`
- **Any distro:** [Download VoiceStudio-linux.tar.gz](https://github.com/TheCrashWizrd8/All-Claude-Projects-Realeased-Here/releases/download/voice-studio-latest/VoiceStudio-linux.tar.gz), unpack it and run `./install.sh` (installs for your user only, no sudo)

Open **Voice Studio** from your app menu, or run `voice-studio`. It serves the app on `localhost` and opens it in its own window in Google Chrome, Microsoft Edge, Brave or Chromium, then quits when you close that window. Needs `python3`. Live captions need **Google Chrome or Microsoft Edge**: Chromium usually can't reach a speech service, and the app tells you when that happens. `voice-studio --no-browser` just serves it so you can open the printed address yourself.

To update, download and install the new package the same way.

## Web
**[Open Voice Studio in your browser](https://thecrashwizrd8.github.io/All-Claude-Projects-Realeased-Here/)**. Works best in Chrome, Edge or Safari. In Chrome or Edge you can install it as an app from the address bar.

## Limits
- Speaker detection is heuristic (pitch and voice tone, no trained model). It works best when distinct voices take turns. Similar voices may merge or one person may split; tune it with the *Voice similarity threshold* slider.
- It can't pull apart people talking at the same time. Mute and Solo silence the audio while the other person speaks.
- Turn *Monitor* off, or wear headphones, or the cleaned audio will feed back.

## Layout
- `web/`: the whole UI and audio processing (`index.html`), plus the web-app manifest, icon and offline service worker. Used as-is by all three versions.
- `Sources/VoiceStudio/main.swift`: the Mac window, microphone permission and native speech recognition.
- `Sources/VoiceStudio/Updater.swift`: in-app updates (Voice Studio menu › Check for Updates…, or the button in the top bar). It also checks quietly at launch.
- `build-app.sh`: builds the Mac app, DMG, zip and `latest.json`.
- `linux/`: the Linux launcher (`voice-studio`, Python, no dependencies), menu entry, icon and per-user installer.
- `build-linux.sh`: builds `VoiceStudio-linux.deb` and `VoiceStudio-linux.tar.gz`.
- `.github/workflows/voice-studio.yml` (repo root) builds Mac and Linux, publishes both to the `voice-studio-latest` release, and deploys `web/` to GitHub Pages.
