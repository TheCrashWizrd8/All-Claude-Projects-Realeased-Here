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

print("Learning from past sorts")
let memory = LearnedMemory()
memory.forget()
let bioTexts = ["Mitosis and meiosis are types of cell division in living organisms.",
                "DNA carries genetic information; genes are inherited from parents.",
                "Enzymes are proteins that speed up chemical reactions in cells."]
for (i, t) in bioTexts.enumerated() {
    if let v = Embedder.vector(fileName: "bio\(i).txt", excerpt: t) {
        memory.add(vector: VectorCodec.encode(v), info: SubjectInfo(subject: "Biology", unit: "Cells", year: "2025"), fileName: "bio\(i).txt")
    }
}
for (i, t) in ["Expand the brackets and simplify the algebraic expression.",
               "Use the quadratic formula to solve the equation for x."].enumerated() {
    if let v = Embedder.vector(fileName: "maths\(i).txt", excerpt: t) {
        memory.add(vector: VectorCodec.encode(v), info: SubjectInfo(subject: "Mathematics", unit: "Algebra", year: "2025"), fileName: "maths\(i).txt")
    }
}
check(memory.count == 5, "examples remembered")
if let q = Embedder.vector(fileName: "cell division worksheet.txt", excerpt: "Describe the stages of mitosis in animal cells and how chromosomes divide.") {
    let near = memory.neighbors(of: q, k: 1).first
    print(String(format: "    closest: %@ (%.3f)", near?.example.subject ?? "-", near?.similarity ?? 0))
    check(near?.example.subject == "Biology", "nearest remembered file has the right subject")
    let guess = memory.guess(for: q, threshold: 0.5, yearMeaning: .calendar)
    check(guess?.info.subject == "Biology", "learned guess picks Biology at a loose threshold")
}
memory.forget()

print("Years and names")
check(YearHint.find(in: "Bio_Quiz_2024.pdf", meaning: .calendar) == "2024", "calendar year from file name")
check(YearHint.find(in: "yr10 chemistry", meaning: .gradeLevel) == "Year 10", "school year from text")
check(YearHint.find(in: "Grade 7 notes", meaning: .gradeLevel) == "Grade 7", "grade from text")
let vocab = Vocabulary(labels: [SubjectInfo(subject: "Mathematics", unit: "Algebra", year: "")])
check(vocab.normalize(SubjectInfo(subject: "maths", unit: "algebra", year: "")).subject == "Mathematics", "maths → Mathematics")
check(vocab.normalize(SubjectInfo(subject: "Maths", unit: "ALGEBRA", year: "")).unit == "Algebra", "unit spelling reused")
check(SubjectInfo(subject: "Biology", unit: "", year: "2025").path(.yearSubjectUnit) == "2025/Biology/General", "folder template order")
check(Embedder.humanize("Bio_unit3-CellQuiz.pdf") == "Bio unit 3 Cell Quiz", "file name split into words")

print(failures == 0 ? "\nAll tests passed" : "\n\(failures) test(s) failed")
exit(failures == 0 ? 0 : 1)
