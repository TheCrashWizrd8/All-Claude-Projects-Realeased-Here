import SwiftUI

struct ContentView: View {
    @AppStorage("tapCount") private var tapCount = 0
    @State private var router = AppRouter.shared
    @State private var results = TestResults.shared
    @State private var search = ""
    @State private var isConfirmingClear = false

    private var sections: [TestSection] {
        guard !search.isEmpty else { return TestCatalog.sections }
        return TestCatalog.sections.compactMap { section in
            let tests = section.tests.filter { $0.title.localizedCaseInsensitiveContains(search) }
            return tests.isEmpty ? nil : TestSection(title: section.title, tests: tests)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if search.isEmpty {
                    SummaryCard()
                }
                ForEach(sections) { section in
                    Section(section.title) {
                        ForEach(section.tests) { TestRow(test: $0) }
                    }
                }
            }
            .navigationTitle("Test App")
            .searchable(text: $search, prompt: "Find a test")
            .toolbar {
                Menu("More", systemImage: "ellipsis.circle") {
                    ShareLink("Share results", item: results.report)
                    Button("Clear results", systemImage: "trash", role: .destructive) {
                        isConfirmingClear = true
                    }
                }
            }
            .confirmationDialog("Clear every test result?", isPresented: $isConfirmingClear, titleVisibility: .visible) {
                Button("Clear results", role: .destructive) { results.clear() }
            }
            .navigationDestination(for: String.self) { id in
                if let test = TestCatalog.all.first(where: { $0.id == id }) {
                    TestPage(test: test)
                }
            }
        }
        .overlay {
            NotchPanel(isOpen: $router.isNotchOpen, taps: tapCount)
        }
        .statusBarHidden(router.isNotchOpen)
        .onOpenURL { router.open($0) }
    }
}

private struct SummaryCard: View {
    @State private var results = TestResults.shared

    var body: some View {
        let total = TestCatalog.all.count
        Section {
            HStack(spacing: 20) {
                ZStack {
                    Circle().stroke(.quaternary, lineWidth: 9)
                    Circle()
                        .trim(from: 0, to: Double(results.passed) / Double(total))
                        .stroke(.green, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("\(results.passed)")
                        .font(.system(.title, design: .rounded, weight: .bold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
                .frame(width: 84, height: 84)

                VStack(alignment: .leading, spacing: 4) {
                    Text("\(results.passed) of \(total) passed")
                        .font(.headline)
                    Text(results.failed == 0 ? "\(total - results.passed) left to try" : "\(results.failed) failed")
                        .foregroundStyle(results.failed == 0 ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
                }
            }
            .padding(.vertical, 6)
            .accessibilityElement(children: .combine)
            .animation(.default, value: results.passed)

            Button {
                Task { await results.runAutomatic() }
            } label: {
                Label(results.running.isEmpty ? "Run quick checks" : "Running…", systemImage: "play.fill")
            }
            .disabled(!results.running.isEmpty)
        }
    }
}

private struct TestRow: View {
    let test: TestCase
    @State private var results = TestResults.shared

    var body: some View {
        if test.isAutomatic {
            Button {
                Task { await results.run(test) }
            } label: {
                label
            }
            .tint(.primary)
        } else {
            NavigationLink(value: test.id) { label }
        }
    }

    private var label: some View {
        HStack {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(test.title)
                    if let note = results.results[test.id]?.note, !note.isEmpty {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } icon: {
                Image(systemName: test.icon)
            }
            Spacer()
            status
        }
    }

    @ViewBuilder
    private var status: some View {
        if results.running.contains(test.id) {
            ProgressView()
        } else if let result = results.results[test.id] {
            Image(systemName: result.passed ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(result.passed ? .green : .red)
                .accessibilityLabel(result.passed ? "Passed" : "Failed")
        }
    }
}

/// Wraps each hands-on test with its steps and the two result buttons.
private struct TestPage: View {
    let test: TestCase
    @Environment(\.dismiss) private var dismiss
    @State private var results = TestResults.shared

    var body: some View {
        VStack(spacing: 0) {
            Text(test.steps)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal)
                .padding(.bottom, 12)
            if case .page(let content) = test.kind {
                content()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle(test.title)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            HStack {
                Button("Didn't work", systemImage: "xmark") { finish(false) }
                    .tint(.red)
                Button("Worked", systemImage: "checkmark") { finish(true) }
                    .tint(.green)
            }
            .buttonStyle(ResultButtonStyle())
            .padding()
            .background(.bar)
        }
    }

    private func finish(_ passed: Bool) {
        results.record(test.id, passed: passed, note: "")
        dismiss()
    }
}

private struct ResultButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button(role: configuration.role, action: configuration.trigger) {
            configuration.label
                .font(.headline)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
    }
}
