import Foundation

/// Your Year 12 (2027 HSC) subjects and modules, built in so you don't have to type them.
/// Taken from your school timetable: Physics, Chemistry, English, Maths, Engineering Studies,
/// VET Entertainment. Everything here can be edited in Subjects & Units.
///
/// Syllabus versions examined in the 2027 HSC:
/// - English Standard 11–12 (2024) and Mathematics Advanced 11–12 (2024): new, first HSC 2027
/// - Physics and Chemistry Stage 6 (2017): new syllabuses don't reach Year 12 until 2027–28
/// - Engineering Studies Stage 6 (2011): new syllabus first examined 2029
/// - Entertainment Industry VET framework (updated 2026): seven HSC focus areas
enum HSC {
    /// Bump when the built-in topics improve; saved subjects get the new words merged in.
    static let topicsVersion = 2

    /// Adds any new built-in topic words to matching subjects/modules you already have.
    /// Never removes or renames anything you've changed.
    static func mergeImprovedTopics(into subjects: [CourseSubject]) -> [CourseSubject] {
        subjects.map { subject in
            guard let builtIn = mySubjects.first(where: { $0.name.lowercased() == subject.name.lowercased() }) else { return subject }
            var s = subject
            s.topics = union(s.topics, builtIn.topics)
            for i in s.units.indices {
                if let u = builtIn.units.first(where: { $0.name.lowercased() == s.units[i].name.lowercased() }) {
                    s.units[i].topics = union(s.units[i].topics, u.topics)
                }
            }
            return s
        }
    }

    private static func union(_ mine: String, _ theirs: String) -> String {
        var list = mine.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let have = Set(list.map { $0.lowercased() })
        for t in theirs.split(separator: ",").map({ $0.trimmingCharacters(in: .whitespaces) }) where !t.isEmpty && !have.contains(t.lowercased()) {
            list.append(t)
        }
        return list.joined(separator: ", ")
    }

    private static func subject(_ name: String, _ topics: String, _ units: [(String, String)]) -> CourseSubject {
        CourseSubject(name: name, units: units.map { CourseUnit(name: $0.0, topics: $0.1) }, topics: topics)
    }

    static let mySubjects: [CourseSubject] = [
        subject("English", "English Standard, HSC English, essays, texts, prescribed texts, analysis, writing", [
            ("Texts and Human Experiences", "human experiences, prescribed text, related text, emotions, storytelling, paradox, anomaly"),
            ("Language, Identity and Culture", "language, identity, culture, voice, community, belonging, representation, heritage"),
            ("Close Study of Literature", "close study, novel, play, poetry, film, characters, themes, prescribed text, close reading"),
            ("The Craft of Writing", "imaginative writing, discursive, persuasive, creative writing, reflection, style, composing, short story"),
        ]),
        subject("Mathematics", "Maths Advanced, maths, equations, graphs, calculus, worked solutions", [
            ("Further Graph Transformations and Modelling", "transformations, dilation, translation, reflection, graphs, functions, modelling, absolute value"),
            ("Differential Calculus", "derivative, differentiation, product rule, quotient rule, chain rule, exponential, logarithm, trigonometric derivatives"),
            ("Integral Calculus", "integration, integral, antiderivative, definite integral, area under curve, trapezoidal rule"),
            ("Applications of Calculus", "stationary points, optimisation, maximise, minimise, concavity, second derivative, curve sketching, rates of change, particle, at rest, displacement"),
            ("Random Variables", "probability distribution, random variable, discrete, continuous, normal distribution, normally distributed, z-score, standard deviation, mean, probability, expected value, variance"),
            ("Financial Mathematics", "interest, compound interest, annuities, loans, depreciation, investment"),
            ("Sequences and Series", "arithmetic sequence, geometric sequence, series, sum, limiting sum, recurrence"),
        ]),
        subject("Physics", "HSC Physics, forces, energy, fields, experiments, practical reports", [
            ("Module 5 - Advanced Mechanics", "projectile, projectile motion, launched, horizontal range, time of flight, initial velocity, circular motion, centripetal force, banked track, torque, gravitational field, orbits, satellites, Kepler's laws, escape velocity"),
            ("Module 6 - Electromagnetism", "charged particles, electric field, magnetic field, motor effect, Faraday's law, Lenz's law, induction, transformers, DC motor, generator"),
            ("Module 7 - The Nature of Light", "electromagnetic spectrum, Maxwell, diffraction, interference, double slit, fringe, wavelength, polarisation, photoelectric effect, photoelectrons, threshold frequency, work function, photon, black body radiation, special relativity, time dilation"),
            ("Module 8 - From the Universe to the Atom", "Big Bang, stars, Hertzsprung-Russell diagram, nuclear fusion, emission spectrum, absorption spectrum, Bohr model, hydrogen atom, de Broglie, radioactive decay, half-life, Standard Model, quarks"),
        ]),
        subject("Chemistry", "HSC Chemistry, reactions, chemicals, practical reports", [
            ("Module 5 - Equilibrium and Acid Reactions", "equilibrium, reversible reaction, Le Chatelier's principle, equilibrium constant, Keq, solubility, Ksp, precipitation"),
            ("Module 6 - Acid/Base Reactions", "acids, bases, pH, titration, buffers, Bronsted-Lowry, neutralisation, indicators, conjugate pairs"),
            ("Module 7 - Organic Chemistry", "hydrocarbons, alkanes, alkenes, alcohols, carboxylic acids, esters, polymers, IUPAC nomenclature, functional groups, fuels"),
            ("Module 8 - Applying Chemical Ideas", "qualitative analysis, flame test, metal ion, ion identification, unknown compound, mass spectrometry, mass spectrum, infrared spectroscopy, infrared spectrum, NMR, carbon-13 NMR, chemical synthesis"),
        ]),
        subject("Engineering", "Engineering Studies, engineering report, materials, mechanics, technical drawing, electronics", [
            ("Civil Structures", "bridges, truss, trusses, method of joints, tension, compression, members, stress, strain, bending moment, shear force, concrete, steel, composites, Young's modulus, corrosion"),
            ("Personal and Public Transport", "cars, trains, bicycles, brakes, friction, engines, ferrous alloys, heat treatment, polymers, electrical systems"),
            ("Aeronautical Engineering", "aircraft, lift, drag, thrust, Bernoulli, flight, aluminium alloys, composites, fluid mechanics, jet engines"),
            ("Telecommunications Engineering", "telecommunications, signals, analogue, digital, binary, logic gates, modulation, satellites, fibre optics, mobile phones, radio, semiconductors, transistors"),
        ]),
        subject("Entertainment", "VET Entertainment Industry, Certificate III Live Production and Technical Services, theatre, events, shows", [
            ("Audio", "microphones, mixing desk, speakers, signal flow, PA system, sound check, cables"),
            ("Customer Service", "front of house, FOH, ushers, patrons, box office, tickets, customer complaints"),
            ("Lighting", "lanterns, lighting desk, DMX, gels, fresnel, profile, LED, rigging, focusing"),
            ("Safety", "WHS, risk assessment, hazards, manual handling, working at heights, PPE, emergency procedures"),
            ("Staging", "stage, set, flats, stage manager, bump in, bump out, rigging, fly system, props"),
            ("Vision", "projector, video, cameras, screens, vision system, vision plan, media server"),
            ("Working in the Entertainment Industry", "careers, roles, contracts, industry, ethics, copyright, teamwork, communication"),
        ]),
    ]
}
