// Prints vector similarities so match thresholds can be chosen from real numbers.
import Foundation
import NaturalLanguage

let docs: [(String, String, String)] = [
    ("gen-quiz1", "Genetics_Quiz_1.pdf", "Unit 3 Genetics Quiz. Q1 What is a gene? Q2 Explain dominant and recessive alleles. Q3 Draw a Punnett square for two heterozygous parents."),
    ("gen-quiz2", "Genetics_Quiz_2.pdf", "Unit 3 Genetics Quiz 2. Q1 Define genotype and phenotype. Q2 What is a homozygous allele? Q3 Complete the Punnett square for a cross."),
    ("gen-notes", "genetics notes.docx", "DNA is a double helix made of nucleotides. Genes are sections of DNA that code for proteins. Chromosomes come in pairs, one from each parent."),
    ("eco-notes", "ecology.docx", "Food chains show the transfer of energy between organisms. Producers are eaten by primary consumers. Ecosystems include biotic and abiotic factors."),
    ("alg-hw", "algebra homework.pdf", "Solve the quadratic equations by factorising. 1) x^2 - 5x + 6 = 0  2) x^2 + 2x - 8 = 0. Show your working and check both roots."),
    ("geo-hw", "geometry sheet.pdf", "Find the area of each triangle and circle. Use Pythagoras' theorem to calculate the missing side of the right-angled triangle."),
    ("ww2-essay", "WW2 essay.docx", "To what extent was the Treaty of Versailles responsible for the outbreak of the Second World War in 1939? Hitler's foreign policy and appeasement."),
    ("ww2-notes", "history notes.txt", "Causes of World War Two: the Treaty of Versailles, the Great Depression, the failure of the League of Nations, and the policy of appeasement."),
    ("eng-essay", "macbeth essay.docx", "How does Shakespeare present ambition in Macbeth? Lady Macbeth persuades her husband to murder King Duncan, showing ambition as destructive."),
]
let background = [
    "The weather today is sunny with a light breeze.", "Please remember to bring your homework tomorrow.",
    "The company reported strong quarterly earnings.", "She cooked pasta with tomato sauce for dinner.",
    "The football match ended in a draw.", "Click the button to download the file.",
    "Our holiday to Spain was relaxing.", "The meeting has been moved to Thursday afternoon.",
    "Read chapter four and answer the questions.", "The train was delayed by twenty minutes.",
    "This invoice is due at the end of the month.", "Write your name at the top of the page.",
    "Photosynthesis converts light into chemical energy.", "Solve for x in the equation below.",
    "The novel explores themes of love and loss.", "The war ended with a peace treaty.",
]

let model = NLEmbedding.sentenceEmbedding(for: .english)!
func vec(_ name: String, _ text: String) -> [Float] { Embedder.vector(fileName: name, excerpt: text)! }
let mu: [Float] = {
    var sum = [Float](repeating: 0, count: model.dimension)
    for s in background { let v = model.vector(for: s)!; for i in 0..<sum.count { sum[i] += Float(v[i]) } }
    return VectorCodec.normalized(sum)
}()
func centered(_ v: [Float]) -> [Float] {
    let d = VectorCodec.similarity(v, mu)
    return VectorCodec.normalized(zip(v, mu).map { $0 - d * $1 })
}
let raw = docs.map { vec($0.1, $0.2) }
let cen = raw.map(centered)
func show(_ title: String, _ vs: [[Float]]) {
    print("\n== \(title)")
    print("".padding(toLength: 10, withPad: " ", startingAt: 0) + docs.map { String($0.0.prefix(9)).padding(toLength: 10, withPad: " ", startingAt: 0) }.joined())
    for (i, d) in docs.enumerated() {
        var line = d.0.padding(toLength: 10, withPad: " ", startingAt: 0)
        for j in docs.indices { line += String(format: "%-10.2f", VectorCodec.similarity(vs[i], vs[j])) }
        print(line)
    }
}
show("raw", raw)
show("centered", cen)
