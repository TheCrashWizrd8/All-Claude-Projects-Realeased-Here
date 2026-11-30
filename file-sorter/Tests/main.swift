// Logic tests for File Sorter. Run with Tests/run-tests.sh on a Mac (no Xcode project needed).
import Foundation

var failures = 0
func check(_ ok: Bool, _ what: String) {
    print(ok ? "  ✓ \(what)" : "  ✗ FAILED: \(what)")
    if !ok { failures += 1 }
}

let fm = FileManager.default
let tmp = fm.temporaryDirectory.appendingPathComponent("filesorter-tests-\(UUID().uuidString)")
try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: tmp) }

func write(_ rel: String, _ text: String) -> URL {
    let url = tmp.appendingPathComponent(rel)
    try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? text.write(to: url, atomically: true, encoding: .utf8)
    return url
}

print("Vectors")
let a = Embedder.vector(fileName: "cells.txt", excerpt: "Photosynthesis happens in the chloroplasts of plant cells. Chlorophyll absorbs light energy.")
let b = Embedder.vector(fileName: "bio notes.txt", excerpt: "Plant cells contain chloroplasts, where light is turned into chemical energy by photosynthesis.")
let c = Embedder.vector(fileName: "algebra.txt", excerpt: "Solve the quadratic equation by factorising. Find both roots of x squared minus five x plus six.")
check(a != nil && b != nil && c != nil, "on-device embedding model produces vectors")
if let a, let b, let c {
    let ab = VectorCodec.similarity(a, b), ac = VectorCodec.similarity(a, c)
    print(String(format: "    biology↔biology %.3f, biology↔maths %.3f", ab, ac))
    check(ab > ac, "similar topics are closer than different topics")
    let packed = VectorCodec.encode(a)
    check(packed.count < 1000, "packed vector is small (\(packed.count) characters)")
    if let back = VectorCodec.decode(packed) {
        check(VectorCodec.similarity(a, back) > 0.99, "vector survives packing")
    } else { check(false, "vector decodes") }
}

print("Two windows at once")
let stressTexts = (0..<16).map { "Window \($0 % 2): differentiate the function and integrate the area under the curve, question \($0)." }
var stressResults = [Int](repeating: 0, count: stressTexts.count)
let stressLock = NSLock()
DispatchQueue.concurrentPerform(iterations: stressTexts.count) { i in
    let v = Embedder.vector(fileName: "file\(i).txt", excerpt: stressTexts[i])
    stressLock.lock(); stressResults[i] = v?.count ?? 0; stressLock.unlock()
}
check(stressResults.allSatisfy { $0 > 0 }, "making vectors from several threads at once works (no crash)")

print("File labels (extended attributes)")
let labelled = write("inbox/quiz.txt", "Genetics quiz")
let meta = FileMeta(subject: "Biology", unit: "Genetics", year: "2025", source: .ai, confidence: nil,
                    vector: a.map(VectorCodec.encode), contentKey: "1-2", pinned: false)
check(MetaStore.write(meta, to: labelled), "label written")
check(MetaStore.read(labelled)?.subject == "Biology", "label read back")
let movedTo = tmp.appendingPathComponent("elsewhere-quiz.txt")
try fm.moveItem(at: labelled, to: movedTo)
check(MetaStore.read(movedTo)?.unit == "Genetics", "label travels with the file when moved")
try fm.moveItem(at: movedTo, to: labelled)
MetaStore.remove(from: labelled)
check(MetaStore.read(labelled) == nil, "label removed")

print("Scanning")
_ = write("inbox/a.txt", "x")
_ = write("inbox/term1/b.txt", "x")
_ = write("inbox/term1/week2/c.txt", "x")
_ = write("inbox/.hidden.txt", "x")
let scan = Scanner.scan(tmp.appendingPathComponent("inbox"))
check(scan.files.count == 4, "finds all visible files recursively (got \(scan.files.count))")
check(scan.tree.fileCount == 4, "tree counts files (got \(scan.tree.fileCount))")
let term1 = scan.tree.find(tmp.appendingPathComponent("inbox/term1").path)
check(term1?.fileCount == 2, "subfolder count includes nested files (got \(term1?.fileCount ?? -1))")
check(term1?.children.first?.name == "week2", "nested subfolder in tree")

print("Sorting and undo")
let inbox = tmp.appendingPathComponent("inbox")
let nested = inbox.appendingPathComponent("term1/week2/c.txt")
let plan = [
    PlannedMove(fileID: nested.path, source: nested, destinationFolder: "Biology/Genetics/2025", info: nil,
                labelSource: nil, confidence: nil, included: true, currentFolder: "term1/week2"),
    PlannedMove(fileID: "skip", source: inbox.appendingPathComponent("a.txt"), destinationFolder: "Maths",
                info: nil, labelSource: nil, confidence: nil, included: false, currentFolder: ""),
]
let result = FileSorter.apply(plan, in: inbox, removeEmptyFolders: true)
check(result.moves.count == 1 && result.failures.isEmpty, "only checked files move")
check(fm.fileExists(atPath: inbox.appendingPathComponent("Biology/Genetics/2025/c.txt").path), "file is in Subject/Unit/Year")
check(!fm.fileExists(atPath: inbox.appendingPathComponent("term1/week2").path), "emptied source folder removed")
check(fm.fileExists(atPath: inbox.appendingPathComponent("term1/b.txt").path), "non-empty folder kept")
check(fm.fileExists(atPath: inbox.appendingPathComponent("a.txt").path), "unchecked file stayed")
let undone = FileSorter.undo(result.moves)
check(undone.failures.isEmpty && fm.fileExists(atPath: nested.path), "undo puts the file back (recreating its folder)")
check(!fm.fileExists(atPath: inbox.appendingPathComponent("Biology").path), "undo removes the folders it created")

_ = write("inbox/dup/Report.txt", "one")
_ = write("inbox/Docs/Report.txt", "two")
let dupe = inbox.appendingPathComponent("dup/Report.txt")
let r2 = FileSorter.apply([PlannedMove(fileID: dupe.path, source: dupe, destinationFolder: "Docs", info: nil,
                                       labelSource: nil, confidence: nil, included: true, currentFolder: "dup")],
                          in: inbox, removeEmptyFolders: false)
check(r2.moves.first?.to.lastPathComponent == "Report (2).txt", "name clash renamed, never overwritten")

print("Combining folders")
_ = write("desk/Notes/physics.txt", "Projectile motion")
_ = write("desk/keep.txt", "stays")
let desk = tmp.appendingPathComponent("desk")
let pfile = desk.appendingPathComponent("Notes/physics.txt")
let combined = FileSorter.apply([PlannedMove(fileID: pfile.path, source: pfile, destinationFolder: "Physics/Module 5",
                                             info: nil, labelSource: nil, confidence: nil, included: true,
                                             currentFolder: "desk/Notes", fromOtherFolder: true)],
                                in: inbox, removeEmptyFolders: true, sourceRoots: [desk])
check(combined.failures.isEmpty && fm.fileExists(atPath: inbox.appendingPathComponent("Physics/Module 5/physics.txt").path),
      "file from another folder is sorted into this folder")
check(!fm.fileExists(atPath: desk.appendingPathComponent("Notes").path), "emptied folder in the other folder is tidied up")
check(fm.fileExists(atPath: desk.path), "the other folder itself is never deleted")
let uncombined = FileSorter.undo(combined.moves)
check(uncombined.failures.isEmpty && fm.fileExists(atPath: pfile.path), "undo sends it back to the other folder")
check(!fm.fileExists(atPath: inbox.appendingPathComponent("Physics").path), "undo removes the folders it made")

print("Learning from past sorts")
let memory = LearnedMemory()
memory.forget()
let remembered: [(String, String, SubjectInfo)] = [
    ("Genetics_Quiz_1.pdf", "Unit 3 Genetics Quiz. Q1 What is a gene? Q2 Explain dominant and recessive alleles. Q3 Draw a Punnett square for two heterozygous parents.",
     SubjectInfo(subject: "Biology", unit: "Unit 3 - Genetics", year: "")),
    ("algebra homework.pdf", "Solve the quadratic equations by factorising. 1) x^2 - 5x + 6 = 0  2) x^2 + 2x - 8 = 0. Show your working and check both roots.",
     SubjectInfo(subject: "Mathematics", unit: "Algebra", year: "")),
    ("WW2 essay.docx", "To what extent was the Treaty of Versailles responsible for the outbreak of the Second World War in 1939? Hitler's foreign policy and appeasement.",
     SubjectInfo(subject: "History", unit: "World War II", year: "")),
]
for (name, text, info) in remembered {
    if let v = Embedder.vector(fileName: name, excerpt: text) {
        memory.add(vector: VectorCodec.encode(v), info: info, fileName: name)
    }
}
check(memory.count == 3, "examples remembered")
let threshold = 0.88 // the app's default strictness
if let q = Embedder.vector(fileName: "Genetics_Quiz_2.pdf", excerpt: "Unit 3 Genetics Quiz 2. Q1 Define genotype and phenotype. Q2 What is a homozygous allele? Q3 Complete the Punnett square for a cross.") {
    let guess = memory.guess(for: q, threshold: threshold, yearMeaning: .calendar)
    print(String(format: "    next quiz in the series → %@ (confidence %.2f)", guess?.info.unit ?? "no instant match", guess?.confidence ?? 0))
    check(guess?.info.unit == "Unit 3 - Genetics", "next quiz in a series is filed instantly with no AI call")
}
if let q = Embedder.vector(fileName: "geometry sheet.pdf", excerpt: "Find the area of each triangle and circle. Use Pythagoras' theorem to calculate the missing side of the right-angled triangle.") {
    check(memory.guess(for: q, threshold: threshold, yearMeaning: .calendar) == nil,
          "a merely related file is NOT auto-filed (goes to the AI instead)")
}
memory.forget()

print("School years by date")
let periods = [SchoolPeriod(name: "Year 12", start: SchoolYears.date(2026, 10, 5), end: SchoolYears.date(2027, 12, 24)),
               SchoolPeriod(name: "Year 11", start: SchoolYears.date(2025, 10, 6), end: SchoolYears.date(2026, 10, 4))]
check(SchoolYears.name(for: SchoolYears.date(2026, 11, 30), in: periods) == "Year 12", "this term is in the current school year")
check(SchoolYears.name(for: SchoolYears.date(2027, 12, 24), in: periods) == "Year 12", "end date is included")
check(SchoolYears.name(for: SchoolYears.date(2026, 3, 1), in: periods) == "Year 11", "earlier date goes to the previous school year")
check(SchoolYears.name(for: SchoolYears.date(2024, 5, 1), in: periods) == "2024", "outside every range → calendar year")

print("Years and names")
check(YearHint.find(in: "Bio_Quiz_2024.pdf", meaning: .calendar) == "2024", "calendar year from file name")
check(YearHint.find(in: "yr10 chemistry", meaning: .gradeLevel) == "Year 10", "school year from text")
check(YearHint.find(in: "Grade 7 notes", meaning: .gradeLevel) == "Grade 7", "grade from text")
let vocab = Vocabulary(labels: [SubjectInfo(subject: "Mathematics", unit: "Algebra", year: "")])
check(vocab.normalize(SubjectInfo(subject: "maths", unit: "algebra", year: "")).subject == "Mathematics", "maths → Mathematics")
check(vocab.normalize(SubjectInfo(subject: "Maths", unit: "ALGEBRA", year: "")).unit == "Algebra", "unit spelling reused")
check(SubjectInfo(subject: "Biology", unit: "", year: "2025").path(.yearSubjectUnit) == "2025/Biology/General", "folder template order")
check(Embedder.humanize("Bio_unit3-CellQuiz.pdf") == "Bio unit 3 Cell Quiz", "file name split into words")

print("Subjects & units")
let course = Course(subjects: [
    CourseSubject(name: "English", units: [CourseUnit(name: "Unit 1"), CourseUnit(name: "Unit 2")]),
    CourseSubject(name: "Engineering", units: [CourseUnit(name: "Unit 3 - Digital Systems", topics: "binary, logic gates")]),
])
check(course.choices.count == 5, "choices include each unit plus a General per subject (got \(course.choices.count))")
check(course.choices.contains { $0.description.contains("binary, logic gates") }, "unit topics are passed to the AI")
check(course.info(forChoice: "Engineering › Unit 3 - Digital Systems").subject == "Engineering", "AI's choice maps back to subject")
check(course.info(forChoice: "engineering > unit 3 - digital systems").unit == "Unit 3 - Digital Systems", "small spelling differences tolerated")
check(course.info(forChoice: Course.notSchoolwork).isUnsorted, "'not schoolwork' goes to Unsorted")
check(course.contains(SubjectInfo(subject: "english", unit: "unit 1", year: "")), "existing label fits the course")
check(!course.contains(SubjectInfo(subject: "English", unit: "Poetry Analysis Of Keats", year: "")), "invented unit doesn't fit, so it gets redone")
let folderTree = FolderNode(url: URL(fileURLWithPath: "/x"), children: [
    FolderNode(url: URL(fileURLWithPath: "/x/English"), children: [
        FolderNode(url: URL(fileURLWithPath: "/x/English/Unit 1"), children: [], fileCount: 1),
        FolderNode(url: URL(fileURLWithPath: "/x/English/2025"), children: [], fileCount: 1)], fileCount: 2)], fileCount: 2)
check(Course.fromFolders(folderTree).first?.units.map(\.name) == ["Unit 1"], "import reads Subject/Unit folders (ignoring year folders)")

print("Built-in HSC subjects")
let hsc = Course(subjects: HSC.mySubjects)
check(HSC.mySubjects.map(\.name) == ["English", "Mathematics", "Physics", "Chemistry", "Engineering", "Entertainment"],
      "your six timetable subjects, named like your existing folders")
check(HSC.mySubjects.first { $0.name == "English" }?.units.count == 4, "English Standard has 4 Year 12 modules")
check(HSC.mySubjects.allSatisfy { $0.units.allSatisfy { !$0.topics.isEmpty } }, "every module has topics for the AI")
check(hsc.choices.contains { $0.label == "Engineering › Telecommunications Engineering" && $0.description.contains("logic gates") },
      "binary / logic gates point the AI to Engineering")
check(hsc.contains(SubjectInfo(subject: "Physics", unit: "Module 7 - The Nature of Light", year: "")), "module labels fit the course")
check(SchoolYears.name(for: SchoolYears.date(2027, 3, 1), in: SchoolYears.defaultPeriods) == "Year 12", "2027 work is Year 12")
check(SchoolYears.name(for: SchoolYears.date(2026, 5, 1), in: SchoolYears.defaultPeriods) == "Year 11", "earlier 2026 work is Year 11")

let mergedHSC = HSC.mergeImprovedTopics(into: [CourseSubject(name: "Physics", units: [CourseUnit(name: "Module 5 - Advanced Mechanics", topics: "my own words")])])
check(mergedHSC[0].units[0].topics.hasPrefix("my own words") && mergedHSC[0].units[0].topics.contains("projectile"),
      "improved topics are added to saved subjects without removing your words")

print("DeepSeek-R1 replies")
let r1Reply = "<think>The file mentions derivatives and the chain rule, so it is calculus {not json}.</think>\n{\"choice\": \"Mathematics\", \"year\": \"Unknown\"}"
let r1JSON = OllamaClassifier.extractJSON(r1Reply).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: String] }
check(r1JSON?["choice"] == "Mathematics", "answer is read correctly even after the model's <think> reasoning")
check(OllamaProfile(model: "deepseek-r1:8b").isReasoning && !OllamaProfile(model: "qwen2.5:7b").isReasoning, "DeepSeek-R1 gets reasoning-model settings")
check((OllamaProfile(model: "deepseek-r1:8b").options["temperature"] as? Double) == 0.6, "DeepSeek-R1 uses its recommended temperature 0.6")

print("Skipping folders")
let skipper = FolderSkipper(paths: ["/r/Games"], names: " subs , Node_Modules")
check(skipper.skips(fileIn: "/r/Games", sortingFrom: "/r"), "file directly in a skipped folder is left out")
check(skipper.skips(fileIn: "/r/Games/Saves/x", sortingFrom: "/r"), "files deeper inside a skipped folder are left out")
check(skipper.skips(fileIn: "/r/School/Subs", sortingFrom: "/r"), "folders skipped by name anywhere (any capitals)")
check(skipper.skips(fileIn: "/r/a/node_modules/b", sortingFrom: "/r"), "name list handles spaces and capitals")
check(!skipper.skips(fileIn: "/r/School", sortingFrom: "/r"), "other folders are not skipped")
check(!skipper.skips(fileIn: "/r/Games", sortingFrom: "/r/Games"), "selecting a skipped folder still lets you sort it")
check(!skipper.skips(fileIn: "/r/Gamesroom", sortingFrom: "/r"), "similar names are not skipped")
check(skipper.isSkipped("/r/Games/Saves", under: "/r") && !skipper.isDirectlySkipped("/r/Games/Saves"), "sidebar knows a subfolder is skipped via its parent")

print("Duplicates and clutter")
let dupDir = tmp.appendingPathComponent("dupes")
_ = write("dupes/Essay.docx", "My essay about Macbeth and ambition.")
_ = write("dupes/Old/Essay (1).docx", "My essay about Macbeth and ambition.")
_ = write("dupes/Essay copy.docx", "My essay about Macbeth and ambition.")
_ = write("dupes/Lab report.pages", "first draft of the lab report")
_ = write("dupes/Lab report final.pages", "final lab report with results")
_ = write("dupes/Module 5.pdf", "projectile motion")
_ = write("dupes/Module 6.pdf", "electromagnetism")
_ = write("dupes/~$Essay.docx", "lock")
_ = write("dupes/movie.crdownload", "partial")
_ = write("dupes/empty.txt", "")
let dupScan = Scanner.scan(dupDir)
let report = DuplicateFinder.find(dupScan.files)
let names = { (ids: [String]) in Set(ids.map { ($0 as NSString).lastPathComponent }) }
check(report.identical.count == 1 && names(report.identical[0].ids) == ["Essay.docx", "Essay (1).docx", "Essay copy.docx"],
      "identical copies found, even in other folders and with other names")
check(report.identical.first.map { ($0.keep as NSString).lastPathComponent } == "Essay.docx", "the copy without “copy”/“(1)” in its name is kept")
check(report.versions.count == 1 && names(report.versions[0].ids) == ["Lab report.pages", "Lab report final.pages"],
      "“Lab report” and “Lab report final” flagged as versions")
check(!report.groups.contains { names($0.ids).contains("Module 5.pdf") }, "“Module 5” and “Module 6” are NOT duplicates")
check(Set(report.clutter.map { ($0.fileID as NSString).lastPathComponent }) == ["~$Essay.docx", "movie.crdownload", "empty.txt"],
      "lock files, unfinished downloads and empty files flagged as clutter")
check(report.extraCopies.count == 2, "two extra copies to set aside")
check(DuplicateFinder.stem("Assignment_v3 FINAL.docx") == "assignment" && DuplicateFinder.stem("Unit 2.docx") == "unit 2",
      "version markers removed from names, but numbers like “Unit 2” kept")

print("Year from the file's own dates")
let periods = SchoolYears.defaultPeriods
check(DocumentDates.writtenYear(in: "Yr 11 Chemistry practice paper", periods: periods) == "Year 11", "“Yr 11” written on a file means Year 11")
check(DocumentDates.writtenYear(in: "Year12 Physics", periods: periods) == "Year 12", "“Year12” (no space) means Year 12")
check(DocumentDates.writtenYear(in: "Data from the year 2019", periods: periods) == nil, "“year 2019” is not a school year")
check(DocumentDates.writtenYear(in: "Year 9 revision", periods: periods) == nil, "a year you don't have set up is ignored")
let written = DocumentDates.writtenDate(in: "Name: Sam   Date: 14 March 2027   Topic: Projectiles")
check(written.map { Calendar.current.component(.year, from: $0) } == 2027, "a date written on the page is read")
check(DocumentDates.writtenDate(in: "Due Friday 3pm") == nil, "dates without a year are ignored")
check(DocumentDates.writtenDate(in: "In 1905 Einstein explained the photoelectric effect") == nil, "historical years are not work dates")
let core = "<cp:coreProperties><dcterms:created xsi:type=\"dcterms:W3CDTF\">2026-11-02T09:15:00Z</dcterms:created><dcterms:modified xsi:type=\"dcterms:W3CDTF\">2026-11-20T10:00:00Z</dcterms:modified></cp:coreProperties>"
let od = DocumentDates.officeDates(core)
check(od.created.map { Calendar.current.component(.month, from: $0) } == 11 && od.modified != nil, "Word's saved created/modified dates are read")
// A real .docx with a created date of 2 Nov 2026, copied today: should be Year 12 (from 5 Oct 2026), not today's date.
let docxDir = tmp.appendingPathComponent("docx-src/docProps")
try fm.createDirectory(at: docxDir, withIntermediateDirectories: true)
try core.write(to: docxDir.appendingPathComponent("core.xml"), atomically: true, encoding: .utf8)
let docx = tmp.appendingPathComponent("Physics prac.docx")
let zip = Process()
zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
zip.currentDirectoryURL = tmp.appendingPathComponent("docx-src")
zip.arguments = ["-q", "-r", docx.path, "docProps"]
try zip.run(); zip.waitUntilExit()
let now = Date()
let wd = DocumentDates.find(url: docx, fileName: docx.lastPathComponent, excerpt: "", created: now, modified: now, periods: periods)
check(wd.reason == "document's created date" && wd.date.map { SchoolYears.name(for: $0, in: periods) } == "Year 12",
      "a copied Word file uses the date saved inside it (\(wd.reason))")
let reused = DocumentDates.pick(created: SchoolYears.date(2019, 2, 1), modified: SchoolYears.date(2027, 3, 1))
check(reused.map { Calendar.current.component(.year, from: $0) } == 2027, "an old template edited years later uses the edit date")
let plain = write("plain.txt", "Some notes")
let pd = DocumentDates.find(url: plain, fileName: "plain.txt", excerpt: "Some notes", created: SchoolYears.date(2026, 3, 1), modified: now, periods: periods)
check(pd.reason == "file dates" && pd.date.map { SchoolYears.name(for: $0, in: periods) } == "Year 11", "files with no inside dates use the earliest Finder date")
let yw = DocumentDates.find(url: plain, fileName: "Year 11 notes.txt", excerpt: "", created: now, modified: now, periods: periods)
check(yw.writtenYear == "Year 11", "a year written in the file name wins")

print(failures == 0 ? "\nAll tests passed" : "\n\(failures) test(s) failed")
exit(failures == 0 ? 0 : 1)
