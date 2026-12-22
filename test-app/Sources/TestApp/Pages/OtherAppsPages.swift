import CoreTransferable
import MessageUI
import PDFKit
import SafariServices
import SwiftUI
import TestAppShared
import UniformTypeIdentifiers
import WebKit

struct BuddyLinkPage: View {
    @State private var router = AppRouter.shared
    @State private var text = "Hello from Test App"
    @State private var message = ""

    var body: some View {
        Form {
            TextField("Message", text: $text)
            Button("Send to Test Buddy", systemImage: "paperplane") { Task { await send() } }
            if let reply = router.lastReply {
                LabeledContent("Reply", value: reply)
            }
            if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
        }
    }

    private func send() async {
        var link = URLComponents(string: "testbuddy://hello")!
        link.queryItems = [URLQueryItem(name: "message", value: text)]
        let opened = await UIApplication.shared.open(link.url!)
        message = opened ? "" : "Test Buddy isn't installed."
    }
}

struct BuddyDataPage: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var count = 0
    @State private var note = ""
    @State private var fromBuddy = ""

    var body: some View {
        Form {
            Stepper("Shared count: \(count)", value: $count)
            TextField("Note for Test Buddy", text: $note)
            LabeledContent("Note from Test Buddy", value: fromBuddy.isEmpty ? "None" : fromBuddy)
            Button("Open Test Buddy", systemImage: "arrow.up.forward.app") {
                UIApplication.shared.open(URL(string: "testbuddy://data")!)
            }
            if SharedStore.folder == nil {
                Text("The shared folder is missing, so this can't work.").foregroundStyle(.red)
            }
        }
        .onChange(of: count) { _, count in SharedStore.defaults.set(count, forKey: SharedStore.Key.sharedCount) }
        .onChange(of: note) { _, note in SharedStore.defaults.set(note, forKey: SharedStore.Key.noteFromTestApp) }
        .onChange(of: scenePhase, initial: true) { _, phase in if phase == .active { load() } }
    }

    private func load() {
        count = SharedStore.defaults.integer(forKey: SharedStore.Key.sharedCount)
        note = SharedStore.defaults.string(forKey: SharedStore.Key.noteFromTestApp) ?? ""
        fromBuddy = SharedStore.defaults.string(forKey: SharedStore.Key.noteFromBuddy) ?? ""
    }
}

struct SharePage: View {
    private let picture = Image(uiImage: SamplePicture.make())

    var body: some View {
        Form {
            ShareLink("Share text", item: "Hello from Test App")
            ShareLink("Share a link", item: URL(string: "https://github.com/TheCrashWizrd8/All-Claude-Projects-Realeased-Here")!)
            ShareLink("Share a picture", item: picture, preview: SharePreview("Test picture", image: picture))
        }
    }
}

/// Not a Form, because iOS ignores drops onto rows of a list.
struct ClipboardPage: View {
    @State private var text = "Copied from Test App"
    @State private var hasCopied = false
    @State private var pasted: String?
    @State private var dropped: String?
    @State private var isOverTarget = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                part("1. Copy", isDone: hasCopied) {
                    TextField("Text", text: $text).textFieldStyle(.roundedBorder)
                    Button("Copy", systemImage: "doc.on.doc") {
                        UIPasteboard.general.string = text
                        hasCopied = true
                    }
                    .buttonStyle(.borderedProminent)
                }
                part("2. Paste", isDone: pasted != nil) {
                    HStack {
                        PasteButton(payloadType: String.self) { items in
                            Task { @MainActor in pasted = items.first }
                        }
                        // iOS asks before letting an app read the clipboard this way.
                        Button("Paste and ask") { pasted = UIPasteboard.general.string }
                            .buttonStyle(.bordered)
                    }
                    Text(pasted ?? "Nothing pasted yet").foregroundStyle(.secondary)
                }
                part("3. Drag and drop", isDone: dropped != nil) {
                    Label("Touch and hold, then drag me", systemImage: "hand.draw")
                        .padding()
                        .background(.tint.opacity(0.2), in: .rect(cornerRadius: 12))
                        .contentShape(.dragPreview, .rect(cornerRadius: 12))
                        .draggable("Dragged text")
                    Text(dropped ?? "Drop here")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 160)
                        .background(isOverTarget ? Color.green.opacity(0.3) : Color.gray.opacity(0.15), in: .rect(cornerRadius: 12))
                        .overlay {
                            RoundedRectangle(cornerRadius: 12)
                                .strokeBorder(isOverTarget ? .green : .secondary, style: StrokeStyle(lineWidth: 2, dash: [8]))
                        }
                        .contentShape(.rect)
                        .dropDestination(for: String.self) { items, _ in
                            dropped = items.first
                            return !items.isEmpty
                        } isTargeted: { isOverTarget = $0 }
                }
            }
            .padding()
        }
    }

    private func part(_ title: String, isDone: Bool, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                if isDone {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .accessibilityLabel("Done")
                }
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 16))
    }
}

struct LinksPage: View {
    @State private var message = ""

    private let links: [(String, String, String)] = [
        ("Shortcuts", "square.2.layers.3d", "shortcuts://"),
        ("Maps", "map", "https://maps.apple.com/?q=coffee"),
        ("Phone (doesn't call)", "phone", "tel://"),
        ("Test App settings", "gear", UIApplication.openSettingsURLString),
        ("Website", "globe", "https://www.apple.com"),
    ]

    var body: some View {
        Form {
            Section("Open") {
                ForEach(links, id: \.0) { title, icon, link in
                    Button(title, systemImage: icon) {
                        Task {
                            let opened = await UIApplication.shared.open(URL(string: link)!)
                            message = opened ? "" : "\(title) didn't open."
                        }
                    }
                }
                if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
            }
            Section("Links that open Test App") {
                ForEach(["testapp://tap?count=5", "testapp://run"], id: \.self) { link in
                    Button(link, systemImage: "doc.on.doc") {
                        UIPasteboard.general.string = link
                        message = "Copied"
                    }
                }
            }
        }
    }
}

struct TextFile: FileDocument {
    static let readableContentTypes: [UTType] = [.plainText]
    var text: String

    init(text: String) { self.text = text }
    init(configuration: ReadConfiguration) throws {
        text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self)
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

struct FilesPage: View {
    @State private var isSaving = false
    @State private var isOpening = false
    @State private var message = "Nothing opened yet"

    var body: some View {
        Form {
            Button("Save a test file", systemImage: "square.and.arrow.down") { isSaving = true }
                .fileExporter(
                    isPresented: $isSaving,
                    document: TextFile(text: "Saved by Test App on \(Date.now.formatted())"),
                    contentType: .plainText,
                    defaultFilename: "Test App"
                ) { result in
                    message = (try? result.get()) == nil ? "Not saved" : "Saved"
                }
            Button("Open a text file", systemImage: "folder") { isOpening = true }
                .fileImporter(isPresented: $isOpening, allowedContentTypes: [.plainText]) { result in
                    message = read(result)
                }
            Text(message)
        }
    }

    private func read(_ result: Result<URL, Error>) -> String {
        do {
            let url = try result.get()
            guard url.startAccessingSecurityScopedResource() else { return "iOS didn't allow that file." }
            defer { url.stopAccessingSecurityScopedResource() }
            return String(try String(contentsOf: url, encoding: .utf8).prefix(500))
        } catch {
            return error.localizedDescription
        }
    }
}

struct ComposePage: View {
    private enum Screen: String, Identifiable {
        case mail, message
        var id: String { rawValue }
    }

    @State private var screen: Screen?

    var body: some View {
        Form {
            Button("Write an email", systemImage: "envelope") { screen = .mail }
                .disabled(!MFMailComposeViewController.canSendMail())
            Button("Write a message", systemImage: "message") { screen = .message }
                .disabled(!MFMessageComposeViewController.canSendText())
            if !MFMailComposeViewController.canSendMail() {
                Text("Email needs an account in the Mail app.").foregroundStyle(.secondary)
            }
        }
        .sheet(item: $screen) { screen in
            switch screen {
            case .mail: MailView().ignoresSafeArea()
            case .message: MessageView().ignoresSafeArea()
            }
        }
    }

    private final class Closer: NSObject, MFMailComposeViewControllerDelegate, MFMessageComposeViewControllerDelegate {
        func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?) {
            controller.dismiss(animated: true)
        }
        func messageComposeViewController(_ controller: MFMessageComposeViewController, didFinishWith result: MessageComposeResult) {
            controller.dismiss(animated: true)
        }
    }

    private struct MailView: UIViewControllerRepresentable {
        func makeCoordinator() -> Closer { Closer() }
        func makeUIViewController(context: Context) -> MFMailComposeViewController {
            let controller = MFMailComposeViewController()
            controller.mailComposeDelegate = context.coordinator
            controller.setSubject("Test App")
            controller.setMessageBody("Written by Test App.", isHTML: false)
            return controller
        }
        func updateUIViewController(_ controller: MFMailComposeViewController, context: Context) {}
    }

    private struct MessageView: UIViewControllerRepresentable {
        func makeCoordinator() -> Closer { Closer() }
        func makeUIViewController(context: Context) -> MFMessageComposeViewController {
            let controller = MFMessageComposeViewController()
            controller.messageComposeDelegate = context.coordinator
            controller.body = "Written by Test App."
            return controller
        }
        func updateUIViewController(_ controller: MFMessageComposeViewController, context: Context) {}
    }
}

struct WebPage: View {
    @State private var isSafariOpen = false
    private let url = URL(string: "https://www.wikipedia.org")!

    var body: some View {
        WebView(url: url)
            .toolbar { Button("Safari view", systemImage: "safari") { isSafariOpen = true } }
            .sheet(isPresented: $isSafariOpen) { SafariView(url: url).ignoresSafeArea() }
    }

    private struct WebView: UIViewRepresentable {
        let url: URL
        func makeUIView(context: Context) -> WKWebView {
            let view = WKWebView()
            view.allowsBackForwardNavigationGestures = true
            view.load(URLRequest(url: url))
            return view
        }
        func updateUIView(_ view: WKWebView, context: Context) {}
    }

    private struct SafariView: UIViewControllerRepresentable {
        let url: URL
        func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
        func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
    }
}

struct PrintPage: View {
    @State private var pdf = Self.makePDF()

    var body: some View {
        PDFPage(data: pdf)
            .toolbar {
                Button("Print", systemImage: "printer") {
                    let printer = UIPrintInteractionController.shared
                    printer.printingItem = pdf
                    printer.present(animated: true)
                }
            }
    }

    private static func makePDF() -> Data {
        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        return UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            context.beginPage()
            NSString("Test App").draw(at: CGPoint(x: 60, y: 60), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 40)])
            NSString("This page was made on your iPhone.").draw(at: CGPoint(x: 60, y: 120), withAttributes: [.font: UIFont.systemFont(ofSize: 18)])
            SamplePicture.make().draw(in: CGRect(x: 60, y: 170, width: 300, height: 200))
        }
    }

    private struct PDFPage: UIViewRepresentable {
        let data: Data
        func makeUIView(context: Context) -> PDFView {
            let view = PDFView()
            view.autoScales = true
            view.document = PDFDocument(data: data)
            return view
        }
        func updateUIView(_ view: PDFView, context: Context) {}
    }
}
