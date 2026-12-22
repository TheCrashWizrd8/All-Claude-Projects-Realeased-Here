import TestBuddyShared
import UIKit
import UniformTypeIdentifiers

/// Saves whatever was shared, shows a short message, then closes.
@objc(ShareViewController)
final class ShareViewController: UIViewController {
    private let label = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        label.font = .preferredFont(forTextStyle: .title3)
        label.numberOfLines = 0
        label.textAlignment = .center
        label.text = "Saving…"
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            label.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            label.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        Task {
            let found = await describeItem()
            if let found { SharedStore.received.insert(found, at: 0) }
            label.text = found.map { "Saved to Test Buddy\n\n\($0)" } ?? "Test Buddy couldn't read that."
            try? await Task.sleep(for: .seconds(1.5))
            extensionContext?.completeRequest(returningItems: nil)
        }
    }

    private func describeItem() async -> String? {
        let items = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        for provider in items.flatMap({ $0.attachments ?? [] }) {
            if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                guard let size = await imageSize(from: provider) else { continue }
                return "Picture, \(Int(size.width)) × \(Int(size.height))"
            }
            if provider.canLoadObject(ofClass: URL.self), let url = await load(URL.self, from: provider) {
                return "Link: \(url.absoluteString)"
            }
            if provider.canLoadObject(ofClass: String.self), let text = await load(String.self, from: provider) {
                return "Text: \(text.prefix(200))"
            }
        }
        return nil
    }

    private func load<T: _ObjectiveCBridgeable>(_ type: T.Type, from provider: NSItemProvider) async -> T?
    where T._ObjectiveCType: NSItemProviderReading {
        await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: type) { value, _ in continuation.resume(returning: value) }
        }
    }

    private func imageSize(from provider: NSItemProvider) async -> CGSize? {
        await withCheckedContinuation { continuation in
            _ = provider.loadDataRepresentation(for: .image) { data, _ in
                continuation.resume(returning: data.flatMap(UIImage.init(data:))?.size)
            }
        }
    }
}
