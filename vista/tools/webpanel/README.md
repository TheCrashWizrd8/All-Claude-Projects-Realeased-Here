# Web remote test (no Mac needed)

`mock-server.py` serves the web remote's page (taken straight from `Sources/Vista/WebPanel.swift`) and answers
`/api/state` and `/api/command` with Vista's real show logic (`VistaCheck --repl`). `test.js` drives it like a phone.

```
swift build -c release --product VistaCheck
python3 tools/webpanel/mock-server.py .build/release/VistaCheck 8765 &
node tools/webpanel/test.js http://127.0.0.1:8765/ /tmp
```
