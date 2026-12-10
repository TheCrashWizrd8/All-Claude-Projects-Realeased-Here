# Voice Studio

Browser app (works great on Mac) that takes live microphone audio and:

- **Cleans it up** – noise suppression, adaptive noise gate, rumble filter, leveler
- **Captions it live** – via the browser's speech recognition (Chrome, Edge, Safari)
- **Separates voices** – detects speakers, labels captions per speaker, Mute/Solo each voice

## Run on a Mac
Double-click `Start Voice Studio.command` (needs Python 3). It serves the app on localhost and opens it. Allow the microphone.

Speaker detection is heuristic (pitch + voice tone), so it works best with distinct voices taking turns; overlapping speech can't be separated.
