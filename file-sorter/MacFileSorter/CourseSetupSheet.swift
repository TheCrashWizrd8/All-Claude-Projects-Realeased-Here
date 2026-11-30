import SwiftUI

/// Where you list your subjects and units. With this set up, the AI picks from your list
/// instead of inventing names, and the topics you write help it choose correctly.
struct CourseSetupSheet: View {
    @EnvironmentObject private var model: SorterModel
    @Environment(\.dismiss) private var dismiss
    @State private var confirmHSC = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Subjects & Units").font(.title2.bold())
                    Spacer()
                    Button {
                        confirmHSC = true
                    } label: {
                        Label("My HSC Subjects", systemImage: "graduationcap")
                    }
                    .help("Load the built-in Year 12 HSC modules for your subjects")
                }
                Text("List your subjects and their units. The AI will only ever choose from this list. Add a few topics to each unit, e.g. Engineering › Unit 3: “binary, logic gates, circuits”. That's what helps it tell subjects apart.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if model.subjects.isEmpty {
                        Text("No subjects yet. Without them, the AI names subjects and units itself, which can give you many near-duplicate units.")
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 20)
                    }
                    ForEach(model.subjects) { subject in
                        SubjectEditor(subjectID: subject.id)
                    }
                }
                .padding(20)
            }

            Divider()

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
        .frame(minWidth: 600, idealWidth: 700, maxWidth: 800, minHeight: 380, idealHeight: 600, maxHeight: 640)
        .confirmationDialog("Load your HSC subjects and modules?", isPresented: $confirmHSC, titleVisibility: .visible) {
            Button("Add Missing Subjects") { model.addMissingHSCSubjects() }
            Button("Replace Everything", role: .destructive) { model.resetToHSCSubjects() }
        } message: {
            Text("English Standard, Maths Advanced, Physics, Chemistry, Engineering Studies and Entertainment, with their Year 12 modules and key topics. “Add Missing” keeps anything you've edited.")
        }
    }
}

/// Edits one subject. Looks the subject up by id each time, so deleting rows never
/// leaves a binding pointing at something that no longer exists.
private struct SubjectEditor: View {
    let subjectID: UUID
    @EnvironmentObject private var model: SorterModel

    private var index: Int? { model.subjects.firstIndex { $0.id == subjectID } }

    private func update(_ change: (inout CourseSubject) -> Void) {
        guard let i = index else { return }
        var copy = model.subjects[i]
        change(&copy)
        model.subjects[i] = copy
    }

    private func text(_ get: @escaping (CourseSubject) -> String,
                      _ set: @escaping (inout CourseSubject, String) -> Void) -> Binding<String> {
        Binding(get: { index.map { get(model.subjects[$0]) } ?? "" },
                set: { value in update { set(&$0, value) } })
    }

    var body: some View {
        if let i = index {
            let subject = model.subjects[i]
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    TextField("Subject", text: text({ $0.name }, { $0.name = $1 }), prompt: Text("Subject name, e.g. Engineering"))
                        .textFieldStyle(.roundedBorder)
                        .font(.headline)
                    Button(role: .destructive) {
                        model.subjects.removeAll { $0.id == subjectID }
                    } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                    .help("Remove subject")
                }
                TextField("Subject topics", text: text({ $0.topics }, { $0.topics = $1 }),
                          prompt: Text("Optional: words that describe the whole subject"))
                    .textFieldStyle(.roundedBorder)
                    .font(.callout)

                ForEach(subject.units) { unit in
                    let unitID = unit.id
                    HStack(spacing: 8) {
                        Image(systemName: "folder").foregroundStyle(.secondary)
                        TextField("Unit", text: unitText(unitID, \.name), prompt: Text("Unit name"))
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 200)
                        TextField("Topics", text: unitText(unitID, \.topics), prompt: Text("Key topics, comma separated"))
                            .textFieldStyle(.roundedBorder)
                        Button {
                            update { $0.units.removeAll { $0.id == unitID } }
                        } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless)
                        .help("Remove unit")
                    }
                    .padding(.leading, 12)
                }

                HStack {
                    Button("Add Unit") { update { $0.units.append(CourseUnit(name: "Unit \($0.units.count + 1)")) } }
                    if subject.units.isEmpty {
                        Button("Add Units 1–4") { update { $0.units = (1...4).map { CourseUnit(name: "Unit \($0)") } } }
                    }
                }
                .buttonStyle(.borderless)
                .padding(.leading, 12)
            }
            .padding(14)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func unitText(_ unitID: UUID, _ field: WritableKeyPath<CourseUnit, String>) -> Binding<String> {
        Binding(
            get: {
                guard let i = index, let u = model.subjects[i].units.first(where: { $0.id == unitID }) else { return "" }
                return u[keyPath: field]
            },
            set: { value in
                update { subject in
                    if let j = subject.units.firstIndex(where: { $0.id == unitID }) { subject.units[j][keyPath: field] = value }
                }
            })
    }
}
