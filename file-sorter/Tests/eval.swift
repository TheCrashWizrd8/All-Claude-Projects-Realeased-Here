// Accuracy check: how well do files get filed into your HSC subjects and modules?
// Usage: build/eval [ollama-model]   (without a model: topic words only, no AI)
import Foundation

struct Case { let file: String; let text: String; let subject: String; let unit: String? }

let cases: [Case] = [
    // Mathematics
    Case(file: "diff_hw3.pdf", text: "Differentiate y = x^3 e^{2x} using the product rule. Hence find the equation of the tangent to the curve at x = 0. Use the chain rule for question 4.", subject: "Mathematics", unit: "Differential Calculus"),
    Case(file: "Q5 area.pdf", text: "Find the area enclosed between y = x^2 and y = 2x by evaluating a definite integral. Check your answer with the trapezoidal rule using 4 subintervals.", subject: "Mathematics", unit: "Integral Calculus"),
    Case(file: "motion worksheet.pdf", text: "A particle moves in a straight line so that its displacement is x = t^3 - 6t^2 + 9t metres. Find when the particle is at rest, its maximum velocity, and where it changes direction. Find the stationary points and their nature.", subject: "Mathematics", unit: "Applications of Calculus"),
    Case(file: "normal dist.docx", text: "The heights of Year 12 students are normally distributed with mean 170 cm and standard deviation 8 cm. Find the z-score of a student 186 cm tall and the probability a randomly chosen student is taller than 180 cm.", subject: "Mathematics", unit: "Random Variables"),
    Case(file: "annuities.pdf", text: "Sam deposits $200 at the end of every month into an account earning 6% p.a. compound interest. Use the future value of an annuity table to find the balance after 10 years. Compare with a reducing balance loan.", subject: "Mathematics", unit: "Financial Mathematics"),
    Case(file: "series.pdf", text: "Find the limiting sum of the geometric series 8 + 4 + 2 + ... Find the 20th term and the sum of the first 20 terms of the arithmetic sequence 3, 7, 11, ...", subject: "Mathematics", unit: "Sequences and Series"),
    Case(file: "transformations.pdf", text: "Describe the sequence of transformations that maps y = f(x) onto y = -2f(x - 1) + 3, including any dilation, reflection and translation, then sketch the graph.", subject: "Mathematics", unit: "Further Graph Transformations and Modelling"),
    Case(file: "Maths_Trial_2027.pdf", text: "Section I. 10 marks. Attempt Questions 1-10. Section II. 90 marks. Attempt Questions 11-30. Reference sheet provided. NESA approved calculators may be used.", subject: "Mathematics", unit: nil),
    Case(file: "optimisation.pdf", text: "A farmer has 400 m of fencing to enclose a rectangular paddock. Find the dimensions that maximise the area, using calculus to justify that it is a maximum by checking concavity with the second derivative.", subject: "Mathematics", unit: "Applications of Calculus"),
    // Engineering
    Case(file: "truss calc.pdf", text: "Use the method of joints to solve the simultaneous equations for the forces in each member of the Pratt truss. State whether each member is in tension or compression.", subject: "Engineering", unit: "Civil Structures"),
    Case(file: "stress strain.pdf", text: "A steel cable of cross-sectional area 50 mm^2 supports a load of 10 kN. Calculate the stress and strain, and use the stress-strain graph to find Young's modulus and the yield point.", subject: "Engineering", unit: "Civil Structures"),
    Case(file: "bridge report.docx", text: "Engineering report on the Sydney Harbour Bridge: identify the type of arch bridge, the materials used (steel, reinforced concrete), corrosion protection and the loads acting on the structure.", subject: "Engineering", unit: "Civil Structures"),
    Case(file: "brakes.docx", text: "Explain how disc brakes on cars convert kinetic energy into heat through friction. Compare drum brakes and regenerative braking on electric trains.", subject: "Engineering", unit: "Personal and Public Transport"),
    Case(file: "flight.pdf", text: "Describe how lift is generated on an aircraft wing using Bernoulli's principle. Explain the four forces of flight: lift, weight, thrust and drag, and how a jet engine produces thrust.", subject: "Engineering", unit: "Aeronautical Engineering"),
    Case(file: "binary logic.pdf", text: "Convert the binary number 1011 to decimal. Draw the truth table for AND, OR and NOT logic gates and design a circuit using logic gates for the given Boolean expression.", subject: "Engineering", unit: "Telecommunications Engineering"),
    Case(file: "telecomms.docx", text: "Compare analogue and digital signals. Explain amplitude modulation and frequency modulation, and how fibre optics and satellites are used in modern telecommunications networks.", subject: "Engineering", unit: "Telecommunications Engineering"),
    // Physics
    Case(file: "projectiles.pdf", text: "A ball is launched at 30 degrees above the horizontal with an initial velocity of 20 m/s. Calculate the maximum height, time of flight and horizontal range of the projectile.", subject: "Physics", unit: "Module 5 - Advanced Mechanics"),
    Case(file: "orbits.pdf", text: "Calculate the orbital radius of a geostationary satellite using Kepler's third law. Find the gravitational field strength at that altitude and the escape velocity from Earth's surface.", subject: "Physics", unit: "Module 5 - Advanced Mechanics"),
    Case(file: "induction.docx", text: "Use Faraday's law and Lenz's law to explain electromagnetic induction in an AC generator. Explain how a transformer steps up voltage and why back emf occurs in a DC motor.", subject: "Physics", unit: "Module 6 - Electromagnetism"),
    Case(file: "double slit.pdf", text: "Describe Young's double slit experiment and explain how the interference pattern supports the wave model of light. Calculate the fringe spacing for red light of wavelength 650 nm.", subject: "Physics", unit: "Module 7 - The Nature of Light"),
    Case(file: "photoelectric.pdf", text: "Explain the photoelectric effect, including threshold frequency and work function. Calculate the maximum kinetic energy of photoelectrons emitted from sodium.", subject: "Physics", unit: "Module 7 - The Nature of Light"),
    Case(file: "atom.docx", text: "Describe the Bohr model of the hydrogen atom and explain the emission spectrum. Calculate the half-life of a radioactive isotope and describe alpha and beta decay.", subject: "Physics", unit: "Module 8 - From the Universe to the Atom"),
    // Chemistry
    Case(file: "equilibrium.pdf", text: "Use Le Chatelier's principle to predict the effect of increasing pressure on the equilibrium position of N2 + 3H2 ⇌ 2NH3. Calculate the equilibrium constant Keq from the concentrations given.", subject: "Chemistry", unit: "Module 5 - Equilibrium and Acid Reactions"),
    Case(file: "titration prac.docx", text: "Titration of hydrochloric acid with standardised sodium hydroxide solution. Calculate the pH at the equivalence point and choose a suitable indicator. Discuss buffers.", subject: "Chemistry", unit: "Module 6 - Acid/Base Reactions"),
    Case(file: "naming.pdf", text: "Name the following alkanes, alkenes and alcohols using IUPAC nomenclature. Write the equation for the esterification of ethanol with ethanoic acid.", subject: "Chemistry", unit: "Module 7 - Organic Chemistry"),
    Case(file: "spectra.pdf", text: "Identify the unknown compound using its mass spectrum, infrared spectrum and carbon-13 NMR spectrum. Explain how a flame test identifies the metal ion.", subject: "Chemistry", unit: "Module 8 - Applying Chemical Ideas"),
    // English
    Case(file: "HSC essay draft.docx", text: "How does the poet use imagery and symbolism to represent the human experience of grief and loss? In your response, analyse the prescribed text and one related text of your own choosing.", subject: "English", unit: "Texts and Human Experiences"),
    Case(file: "identity essay.docx", text: "Discuss how language shapes identity and reflects culture in the texts you have studied. Consider how the composer gives voice to a community and their sense of belonging.", subject: "English", unit: "Language, Identity and Culture"),
    Case(file: "creative piece.docx", text: "Compose an imaginative short story that experiments with narrative voice and structure. Include a 300-word reflection explaining the stylistic choices in your writing.", subject: "English", unit: "The Craft of Writing"),
    Case(file: "novel notes.docx", text: "Close study of the novel: analyse how the author develops the protagonist's character and explores themes of power through the narrative.", subject: "English", unit: "Close Study of Literature"),
    // Entertainment
    Case(file: "PA setup.pdf", text: "Set up the PA system for the concert: connect the microphones to the mixing desk, check the signal flow to the speakers and run a sound check.", subject: "Entertainment", unit: "Audio"),
    Case(file: "risk assessment.docx", text: "Complete a risk assessment for the bump in. Identify hazards, manual handling risks and the PPE required for working at heights.", subject: "Entertainment", unit: "Safety"),
    Case(file: "lighting plot.pdf", text: "Patch the lanterns to DMX channels on the lighting desk. Focus the fresnels and profiles, and add gels to the LED washes.", subject: "Entertainment", unit: "Lighting"),
    Case(file: "FOH procedures.docx", text: "Front of house procedures for ushers: checking tickets at the box office, helping patrons to their seats and handling customer complaints.", subject: "Entertainment", unit: "Customer Service"),
]

// --force-ai N: hide the topic words and let the AI decide N mixed files on its own.
let args = Array(CommandLine.arguments.dropFirst())
let forceAI = args.firstIndex(of: "--force-ai").flatMap { Int(args[$0 + 1]) }
let modelName = args.first { !$0.hasPrefix("--") && Int($0) == nil }
let course: Course = forceAI == nil ? Course(subjects: HSC.mySubjects)
    : Course(subjects: HSC.mySubjects.map { s in
        var s = s; s.topics = ""; s.units = s.units.map { var u = $0; u.topics = ""; return u }; return s })
let evalCases: [Case] = forceAI.map { n in stride(from: 0, to: cases.count, by: max(1, cases.count / n)).prefix(n).map { cases[$0] } } ?? cases
var classifier: (any SubjectClassifier)?
if let modelName {
    let c = OllamaClassifier(model: modelName)
    do { try await c.checkAvailability(); classifier = c } catch { print("Ollama unavailable: \(error.localizedDescription)"); exit(2) }
}
print("Mode: \(modelName.map { "topics + AI (\($0))" } ?? "topic words only (no AI)")\(forceAI != nil ? ", topic words hidden (AI decides alone)" : "")\n")

var subjectRight = 0, unitRight = 0, unitTotal = 0, aiCalls = 0
for c in evalCases {
    let start = Date()
    var r: CoursePipeline.Result?
    do {
        r = try await CoursePipeline.classify(fileName: c.file, excerpt: c.text, course: course, similar: [],
                                              yearMeaning: .schoolPeriods, classifier: classifier)
    } catch { print("  error for \(c.file): \(error.localizedDescription) after \(Int(Date().timeIntervalSince(start)))s") }
    let got = r?.info
    let sOK = got?.subject == c.subject
    let uOK = c.unit == nil || got?.unit == c.unit
    if sOK { subjectRight += 1 }
    if c.unit != nil { unitTotal += 1; if sOK && uOK { unitRight += 1 } }
    if r?.source == .ai { aiCalls += 1 }
    let mark = sOK && uOK ? "✓" : (sOK ? "~" : "✗")
    print("\(mark) \(c.file.padding(toLength: 22, withPad: " ", startingAt: 0)) → \(got?.subject ?? "nil") › \(got?.unit ?? "-")  [\(r?.source.badge ?? "-")\(r?.source == .ai ? String(format: " %.1fs", Date().timeIntervalSince(start)) : "")]" + (sOK && uOK ? "" : "   expected \(c.subject) › \(c.unit ?? "any")"))
}
let sAcc = Double(subjectRight) / Double(evalCases.count), uAcc = Double(unitRight) / Double(max(unitTotal, 1))
print(String(format: "\nSubject accuracy: %d/%d (%.0f%%)", subjectRight, evalCases.count, sAcc * 100))
print(String(format: "Module accuracy:  %d/%d (%.0f%%)", unitRight, unitTotal, uAcc * 100))
print("Files that needed the AI: \(aiCalls)")
// Topic words alone must get almost every subject right.
if modelName == nil && forceAI == nil && sAcc < 0.9 { print("FAILED: subject accuracy below 90%"); exit(1) }
