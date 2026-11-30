#!/bin/bash
# Builds an unsandboxed debug copy, fills a demo folder with labelled files,
# and screenshots each screen so the UI can be checked without a person.
set -euo pipefail
cd "$(dirname "$0")/.."
[ -d MacFileSorter.xcodeproj ] || xcodegen
xcodebuild -project MacFileSorter.xcodeproj -target MacFileSorter -configuration Debug \
  SYMROOT="$PWD/build/shots" CODE_SIGN_IDENTITY="-" CODE_SIGN_ENTITLEMENTS="" -quiet build
APP="$PWD/build/shots/Debug/MacFileSorter.app"

DEMO="$PWD/build/demo/School"
rm -rf "$PWD/build/demo"; mkdir -p "$DEMO/Term 4/Week 2" "$DEMO/Downloads stuff"
label() { # file subject unit source
  local f="$1" key; key="$(stat -f%z "$f")-$(stat -f%m "$f")"
  xattr -w 'com.filesorter.label#S' "{\"version\":1,\"subject\":\"$2\",\"unit\":\"$3\",\"year\":\"\",\"source\":\"$4\",\"confidence\":0.93,\"contentKey\":\"$key\",\"pinned\":false,\"labeledAt\":0}" "$f"
}
mk() { echo "$2" > "$DEMO/$1"; }
mk "Macbeth essay draft.txt" "How does Shakespeare present ambition in Macbeth?"
mk "Persuasive speech.txt" "Should school start later? Persuasive techniques."
mk "Term 4/Logic gates report.txt" "Binary numbers and AND OR NOT gates."
mk "Term 4/Week 2/Binary worksheet.txt" "Convert 1011 to decimal."
mk "Term 4/Gears homework.txt" "Calculate gear ratios."
mk "Term 4/Week 2/Poetry notes.txt" "Imagery and metaphor."
mk "Downloads stuff/random receipt.txt" "Receipt total 12.50"
mk "Downloads stuff/Unit 2 text response.txt" "The novel explores identity."
mk "unlabelled quiz.txt" "Quiz with no label yet"
label "$DEMO/Macbeth essay draft.txt" English "Unit 1" ai
label "$DEMO/Persuasive speech.txt" English "Unit 2" similar
label "$DEMO/Term 4/Logic gates report.txt" Engineering "Unit 3 - Digital Systems" ai
label "$DEMO/Term 4/Week 2/Binary worksheet.txt" Engineering "Unit 3 - Digital Systems" similar
label "$DEMO/Term 4/Gears homework.txt" Engineering "Unit 4 - Mechanical" user
label "$DEMO/Term 4/Week 2/Poetry notes.txt" English "Unit 1" ai
label "$DEMO/Downloads stuff/Unit 2 text response.txt" English "Unit 2" ai
label "$DEMO/Downloads stuff/random receipt.txt" Unknown "" ai
# Duplicates and clutter
cp "$DEMO/Macbeth essay draft.txt" "$DEMO/Downloads stuff/Macbeth essay draft (1).txt"
cp "$DEMO/Persuasive speech.txt" "$DEMO/Term 4/Persuasive speech copy.txt"
echo "older version" > "$DEMO/Term 4/Poetry notes v1.txt"
: > "$DEMO/Downloads stuff/~\$Essay.docx"

OUT="$PWD/build/screens"; rm -rf "$OUT"; mkdir -p "$OUT"
system_profiler SPDisplaysDataType | grep -i resolution > "$OUT/display.txt" || true
sw_vers > "$OUT/macos-version.txt"
shot() {
  local name="$1"; shift
  "$APP/Contents/MacOS/MacFileSorter" "$@" > "$OUT/$name.log" 2>&1 &
  local pid=$!
  sleep 2; osascript -e 'tell application "System Events" to set frontmost of (first process whose unix id is '"$pid"') to true' 2>/dev/null || true
  sleep 6
  screencapture -x "$OUT/$name.png"
  # Where is the app's main thread right now? (finds hangs)
  sample "$pid" 2 -file "$OUT/$name.sample.txt" >/dev/null 2>&1 || true
  if ! kill -0 "$pid" 2>/dev/null; then echo "CRASHED or exited" >> "$OUT/$name.log"; fi
  kill "$pid" 2>/dev/null || true
  sleep 2
  defaults read com.example.MacFileSorter 2>/dev/null | grep -iE "frame|window" | head -5 >> "$OUT/$name.log" || true
}
shot 1-welcome
shot 2-top-level --demo-folder "$DEMO" --demo-course
shot 3-with-subfolders --demo-folder "$DEMO" --demo-subfolders --demo-course
shot 4-group-open --demo-folder "$DEMO" --demo-subfolders --demo-course --demo-group English
shot 5-subfolder --demo-folder "$DEMO" --demo-scope "Term 4" --demo-subfolders --demo-course
shot 6-course-sheet --demo-folder "$DEMO" --demo-hsc --demo-sheet course
shot 6b-course-sheet-empty --demo-folder "$DEMO" --demo-sheet course
shot 7-options-sheet --demo-folder "$DEMO" --demo-sheet options
shot 8-skipped --demo-folder "$DEMO" --demo-subfolders --demo-skip "Downloads stuff"
shot 10-duplicates --demo-folder "$DEMO" --demo-subfolders --demo-course --demo-sheet duplicates

# Two windows analysing different folders at the same time.
DEMO2="$PWD/build/demo/Desktop"
mkdir -p "$DEMO2"
for i in $(seq 1 250); do
  echo "Differentiate y = x^$i using the chain rule and find the stationary points. Integral calculus question $i." > "$DEMO2/maths $i.txt"
  echo "Projectile launched at $i m/s; find the time of flight and range. Faraday's law induction question $i." > "$DEMO/physics $i.txt"
done
two() {
  "$APP/Contents/MacOS/MacFileSorter" --demo-folder "$DEMO" --demo-folder2 "$DEMO2" --demo-two-windows --demo-analyze --demo-hsc --demo-subfolders > "$OUT/9-two-windows.log" 2>&1 &
  local pid=$!
  sleep 25
  screencapture -x "$OUT/9-two-windows.png"
  if kill -0 "$pid" 2>/dev/null; then echo "STILL RUNNING (no crash)" >> "$OUT/9-two-windows.log"; else echo "CRASHED or exited" >> "$OUT/9-two-windows.log"; fi
  kill "$pid" 2>/dev/null || true
  sleep 2
}
two
# Any crash reports
for f in ~/Library/Logs/DiagnosticReports/*MacFileSorter* /Library/Logs/DiagnosticReports/*MacFileSorter*; do
  [ -f "$f" ] && head -120 "$f" > "$OUT/crash-$(basename "$f").txt"
done
ls -la "$OUT"
