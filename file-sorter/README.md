# File Sorter for macOS

Sorts the loose files in a folder you choose into subfolders. The main mode uses a **local AI model** that reads each file and files it as:

    Subject / Unit / Year
    e.g. Biology/Unit 3 - Genetics/2025/worksheet.pdf

Other modes sort by Type, Month or Extension, without using AI.

## How subject sorting works
1. Choose a folder and click **Analyze**. For each file, the app pulls out a short excerpt of its contents:
   - PDFs: text from the first few pages. Scanned PDFs are run through text recognition (OCR).
   - Images: text recognition, so photos of worksheets and notes work.
   - Word, RTF, HTML and text files: their text.
   - PowerPoint (.pptx): text from the first three slides.
   - Anything else: just the file name.
2. The excerpt and the file name go to a model running on your Mac, which answers with the subject, unit and year.
   Nothing is uploaded anywhere.
3. Names are kept consistent. "Maths", "math" and "Mathematics" all become one folder, and existing folders from earlier sorts are reused.
4. Check the preview. Click **Edit** on any file to fix the AI's guess, then click **Sort**. **Undo** puts everything back.

**"Year" setting:**
- *Calendar year* (e.g. 2025): uses the year the file mentions. If it doesn't mention one, the file's last-modified year is used.
- *School year / grade* (e.g. Year 10): uses the year level the file mentions. If it doesn't mention one, the file goes in "Unknown Year".

## AI engines (both local, neither needs admin)
- **Apple Intelligence** (default): needs macOS 26+ on Apple Silicon, with Apple Intelligence turned on in
  System Settings → Apple Intelligence & Siri. There's nothing to download. Building the app needs Xcode 26+.
- **Ollama**: for Macs without Apple Intelligence. Download it from ollama.com and drag it into Applications
  (or ~/Applications). Skip the prompt to install the command-line tool if it asks for a password. Then download a model:
      ~/Applications/Ollama.app/Contents/Resources/ollama pull llama3.2
  (If the command-line tool is installed, `ollama pull llama3.2` works too.) Then choose Ollama in the app and enter the model name.

## No admin permissions
The app is sandboxed. It can only touch the folder you pick in the Open panel.
Its only network access is to Ollama on your own Mac (127.0.0.1).

## Build & make a DMG (needs Xcode + XcodeGen, no sudo)
    brew install xcodegen
    ./build-dmg.sh
This creates `FileSorter.dmg`. If macOS blocks the app the first time, run:
    xattr -dr com.apple.quarantine "/Applications/File Sorter.app"
or go to System Settings → Privacy & Security → **Open Anyway**.
