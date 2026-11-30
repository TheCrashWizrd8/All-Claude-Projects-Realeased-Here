# File Sorter for macOS

Sorts files into folders such as **Subject › Unit › Year** using a local AI model. Nothing is uploaded, and no admin password is needed.

**[Download FileSorter.dmg](https://github.com/TheCrashWizrd8/All-Claude-Projects-Realeased-Here/releases/download/file-sorter-latest/FileSorter.dmg)**
After dragging it into `~/Applications`, run:
`xattr -dr com.apple.quarantine ~/Applications/"File Sorter.app"`

## How it works
1. **Choose a big folder once.** It's indexed in seconds. File names and saved labels are read, but the AI isn't used yet.
2. **Pick any folder or subfolder in the sidebar.** Analyse and sort just that part. Turn on *Include subfolders* to cover everything below it.
3. **Analyze.** Each file gets text extraction (PDF, Word, PowerPoint, images via OCR), a vector, and a subject / unit / year label.
   Labels are saved on the file as soon as each one is done. Stopping, switching folders or quitting never loses work, and nothing is analysed twice.
4. **Review.** Results appear as cards. Open one to check or uncheck files, edit a file, use *Edit All* to rename or merge a group, or pin files so they never move.
   Badges show where each label came from: **AI**, **Learned** (matched a file you'd already sorted), or **You**.
5. **Sort**, then **Undo** if you want. Nothing is ever deleted or overwritten.

## Subjects & units (recommended)
Open **Subjects & Units…** in the sidebar and list your subjects, each with its units. For example:
- English: Unit 1–4
- Engineering: Unit 3 - Digital Systems, with topics "binary, logic gates, circuits"

The AI then **has to choose from your list**, so it can't invent dozens of units. The topics you write are what help it tell subjects apart.
Use **Import from Folders** to read an existing Subject/Unit folder structure.
Any AI label that doesn't fit your list is analysed again. Labels you set yourself are always kept.

## The label on each file
Each file gets a small extended attribute called `com.filesorter.label`, about 1 KB. It holds:
- the subject, unit and year
- where the label came from
- whether the file is pinned
- a **512-number vector** made by Apple's on-device sentence-embedding model
It moves with the file. To see it in Terminal: `xattr -p 'com.filesorter.label#S' somefile.pdf`

## Learning
Everything you sort or correct is remembered as a (vector → label) pair.
When a new file is a **near-copy** of one you've sorted, it's filed the same way instantly, without the AI. Examples: the next quiz in a series, another worksheet from the same template, a new version of a document.
Measured: two quizzes in the same series score about 0.95. Unrelated subjects can still score about 0.6, so only near-copies are trusted.
Other close matches are shown to the AI as examples, which keeps its naming consistent. You can adjust the strictness, or clear what's been learned, in Options.

## Years
In Options, "Year" can mean:
- **My school years (by date)** (default): name each school year and give it start and end dates, e.g. *Year 12: 5 Oct 2026 → 24 Dec 2027*.
  Each file goes into the school year its date falls in (the earlier of created / last changed). Editing the dates re-sorts instantly.
- **Calendar year**: a year written in the file, otherwise its last-modified year.
- **School year / grade**: a year level written in the file, e.g. "Year 10".

## Skipping folders
- **Right-click a folder in the sidebar → Skip This Folder.** Its files, including everything inside it, are left out when you analyse or sort any folder above it.
  You can still select it and sort it on its own. Right-click again to stop skipping it.
- **Options → Always skip folders named**, e.g. `Subs, Games`, skips every folder with that name, wherever it is.

## More options
- Folder layout: Subject › Unit › Year, Year › Subject › Unit, Subject › Year, and more
- Leave files the AI can't place where they are
- Skip apps and installers
- Ignore file extensions
- Remove folders left empty after sorting
- Other sort modes: By Type, By Month, By Extension

## AI engines (both local)
- **Apple Intelligence**: macOS 26+ on Apple Silicon, turned on in System Settings.
- **Ollama**: for other Macs. Install from ollama.com into Applications, then `ollama pull llama3.2`.

## Building
GitHub Actions builds the DMG and runs the logic tests (`Tests/run-tests.sh`) on every push.
To build locally you need Xcode and XcodeGen: `./build-dmg.sh`
