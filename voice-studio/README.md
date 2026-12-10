# Voice Studio for macOS

Listens to your microphone live and:

- **Cleans the audio up**: noise suppression and echo cancel, an adaptive noise gate, a rumble filter and a voice leveler.
- **Captions it**: live captions using macOS speech recognition (on-device when your language supports it).
- **Separates the voices**: detects who is speaking (up to 6), labels each caption by speaker, and lets you **Mute** or **Solo** any voice.

Nothing is uploaded by the app. Record the cleaned audio or save the transcript from the top bar.

**[Download VoiceStudio.dmg](https://github.com/TheCrashWizrd8/All-Claude-Projects-Realeased-Here/releases/download/voice-studio-latest/VoiceStudio.dmg)**
After dragging it into `~/Applications`, run:
`xattr -dr com.apple.quarantine ~/Applications/"Voice Studio.app"`
Then allow **Microphone** and **Speech Recognition** when macOS asks.

## Limits
- Speaker detection is heuristic (pitch and voice tone, no trained model). It works best when distinct voices take turns. Similar voices may merge or one person may split; tune it with the *Voice similarity threshold* slider.
- It can't pull apart people talking at the same time. Mute and Solo silence the audio while the other person speaks.
- Turn *Monitor* off, or wear headphones, or the cleaned audio will feed back.

## Layout
- `web/index.html`: the whole UI and audio processing (also runs in Chrome or Safari from `http://localhost`).
- `Sources/VoiceStudio/main.swift`: the Mac window, microphone permission and native speech recognition.
- `Sources/VoiceStudio/Updater.swift`: in-app updates (Voice Studio menu › Check for Updates…, or the button in the top bar). It also checks quietly at launch.
- `build-app.sh`: builds the app, DMG, zip and `latest.json`.
