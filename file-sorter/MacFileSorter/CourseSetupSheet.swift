import SwiftUI

/// Where you list your subjects and units. With this set up, the AI picks from your list
/// instead of inventing names, and the topics you write help it choose correctly.
struct CourseSetupSheet: View {
    @EnvironmentObject private var model: SorterModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Subjects & Units").font(.title2.bold())
                Text("List your subjects and their units. The AI will only ever choose from this list. Add a few topics to each unit, e.g. Engineering › Unit 3: “binary, logic gates, circuits”. That's what helps it tell subjects apart.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)

            Form {
                if model.subjects.isEmpty {
                    Section {
                        Text("No subjects yet. Without them, the AI names subjects and units itself, which can give you many near-duplicate units.")
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach($model.subjects) { $subject in
                    Section {
                        HStack {
                            TextField("Subject", text: $subject.name, prompt: Text("e.g. Engineering"))
                                .font(.headline)
                            Button(role: .destructive) {
                                let id = subject.id
                                model.subjects.removeAll { $0.id == id }
                            } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                            .help("Remove subject")
                        }
                        TextField("Subject topics (optional)", text: $subject.topics,
                                  prompt: Text("Words that describe the whole subject"))
                            .font(.callout)
                        ForEach($subject.units) { $unit in
                            HStack(alignment: .firstTextBaseline) {
                                Image(systemName: "folder").foregroundStyle(.secondary)
                                TextField("Unit", text: $unit.name, prompt: Text("Unit name"))
                                    .frame(width: 190)
                                TextField("Topics", text: $unit.topics, prompt: Text("Key topics, comma separated"))
                                Button {
                                    let id = unit.id
                                    subject.units.removeAll { $0.id == id }
                                } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.borderless)
                            }
                        }
                        HStack {
                            Button("Add Unit") { subject.units.append(CourseUnit(name: "Unit \(subject.units.count + 1)")) }
                            if subject.units.isEmpty {
                                Button("Add Units 1–4") {
                                    subject.units = (1...4).map { CourseUnit(name: "Unit \($0)") }
                                }
                            }
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Button("Add Subject") {
                    model.subjects.append(CourseSubject(name: "", units: (1...4).map { CourseUnit(name: "Unit \($0)") }))
                }
                Button("Import from Folders") { model.importCourseFromFolders() }
                    .help("Reads existing Subject/Unit folders in the selected folder")
                Spacer()
                Text("Labels that don't fit this list will be analysed again.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 680, height: 640)
    }
}
