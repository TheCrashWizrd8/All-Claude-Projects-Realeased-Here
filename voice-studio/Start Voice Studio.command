#!/bin/bash
# Double-click on macOS: serves the app on localhost (needed for mic access) and opens it.
cd "$(dirname "$0")"
PORT=8765
echo "Voice Studio running at http://localhost:$PORT  (close this window to quit)"
( sleep 1; if [ -d "/Applications/Google Chrome.app" ]; then open -a "Google Chrome" "http://localhost:$PORT"; else open "http://localhost:$PORT"; fi ) &
exec python3 -m http.server $PORT --bind 127.0.0.1
