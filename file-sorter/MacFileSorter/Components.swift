import SwiftUI

struct Backdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.16, green: 0.10, blue: 0.40),
                                    Color(red: 0.38, green: 0.14, blue: 0.52),
                                    Color(red: 0.07, green: 0.33, blue: 0.50)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(Color(red: 0.95, green: 0.35, blue: 0.75).opacity(0.25))
                .frame(width: 520).blur(radius: 120).offset(x: 260, y: -220)
            Circle().fill(Color(red: 0.20, green: 0.85, blue: 0.90).opacity(0.18))
                .frame(width: 480).blur(radius: 120).offset(x: -280, y: 260)
        }
        .ignoresSafeArea()
    }
}

/// The big round glowing action button.
struct OrbButton: View {
    let title: String
    let systemImage: String
    var progress: Double? = nil
    var size: CGFloat = 132
    var enabled: Bool = true
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(.white.opacity(0.10)).frame(width: size + 26, height: size + 26)
                if let progress {
                    Circle().stroke(.white.opacity(0.15), lineWidth: 6).frame(width: size + 26, height: size + 26)
                    Circle().trim(from: 0, to: progress)
                        .stroke(AngularGradient(colors: [.cyan, .pink, .cyan], center: .center),
                                style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: size + 26, height: size + 26)
                        .animation(.easeOut, value: progress)
                }
                Circle()
                    .fill(LinearGradient(colors: [Color(red: 0.98, green: 0.45, blue: 0.80),
                                                  Color(red: 0.45, green: 0.35, blue: 0.98)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: size, height: size)
                    .shadow(color: Color(red: 0.98, green: 0.45, blue: 0.80).opacity(hover && enabled ? 0.8 : 0.5),
                            radius: hover && enabled ? 30 : 20)
                VStack(spacing: 5) {
                    Image(systemName: systemImage).font(.system(size: size * 0.2, weight: .semibold))
                    Text(title).font(.system(size: size * 0.13, weight: .semibold))
                        .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
                        .padding(.horizontal, size * 0.12)
                }
            }
            .scaleEffect(hover && enabled ? 1.04 : 1)
            .opacity(enabled ? 1 : 0.45)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: hover)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .onHover { hover = $0 }
    }
}

struct GlassButton: View {
    let title: String
    let systemImage: String
    var enabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.callout.weight(.medium))
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(.white.opacity(0.12), in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.18)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
    }
}

struct HeroIcon: View {
    let symbol: String
    var tint: Color = .white
    var body: some View {
        ZStack {
            Circle().fill(.white.opacity(0.08)).frame(width: 150, height: 150)
            Circle().fill(.white.opacity(0.10)).frame(width: 112, height: 112)
            Image(systemName: symbol).font(.system(size: 50, weight: .medium)).foregroundStyle(tint)
        }
    }
}

struct Pill: View {
    let symbol: String
    let text: String
    var body: some View {
        Label(text, systemImage: symbol)
            .font(.callout.weight(.medium))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background(.white.opacity(0.12), in: Capsule())
    }
}

/// Shows where a label came from: the AI, learned from similar files, or you.
struct SourceBadge: View {
    let source: LabelSource
    let confidence: Double?

    var body: some View {
        let text: String = {
            if source == .similar, let c = confidence { return "\(source.badge) \(Int(c * 100))%" }
            return source.badge
        }()
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(color.opacity(0.35), in: Capsule())
            .help(help)
    }

    private var color: Color {
        switch source {
        case .ai: return .purple
        case .similar: return .teal
        case .user: return .green
        case .topics: return .blue
        }
    }

    private var help: String {
        switch source {
        case .ai: return "Chosen by the AI model"
        case .similar: return "Matched to similar files you've sorted before (no AI call needed)"
        case .user: return "Set by you"
        case .topics: return "Matched by the topics you listed for this module (no AI needed)"
        }
    }
}

/// Picks an icon and a stable colour for each folder card.
enum Palette {
    private static let symbols: [(keys: [String], symbol: String)] = [
        (["math", "algebra", "calculus", "statistic", "geometry"], "function"),
        (["biolog"], "leaf.fill"),
        (["chem"], "testtube.2"),
        (["physic"], "atom"),
        (["english", "literature", "writing"], "text.book.closed.fill"),
        (["history"], "building.columns.fill"),
        (["geograph"], "globe.europe.africa.fill"),
        (["computer", "coding", "programming"], "chevron.left.forwardslash.chevron.right"),
        (["art", "design"], "paintpalette.fill"),
        (["music"], "music.note"),
        (["french", "spanish", "german", "chinese", "japanese", "latin", "language"], "character.bubble.fill"),
        (["econ", "business"], "chart.line.uptrend.xyaxis"),
        (["physical education", "sport"], "figure.run"),
        (["unsorted", "other"], "questionmark.folder.fill"),
        (["year", "grade"], "graduationcap.fill"),
        (["image"], "photo.fill"), (["video"], "film.fill"), (["audio"], "waveform"),
        (["pdf"], "doc.richtext.fill"), (["document"], "doc.text.fill"),
        (["spreadsheet"], "tablecells.fill"), (["presentation"], "rectangle.on.rectangle"),
        (["archive"], "archivebox.fill"), (["code"], "chevron.left.forwardslash.chevron.right"),
        (["font"], "textformat"), (["installer"], "shippingbox.fill"), (["application"], "app.fill"),
    ]

    static func symbol(for name: String) -> String {
        let n = name.lowercased()
        if n.range(of: #"^\d{4}(-\d{2,4})?$"#, options: .regularExpression) != nil { return "calendar" }
        // Match whole words (so "Second Language" isn't Economics and "Earth" isn't Art).
        let words = n.split { !$0.isLetter }.map(String.init)
        func matches(_ key: String) -> Bool {
            key.contains(" ") ? n.contains(key) : words.contains { $0.hasPrefix(key) }
        }
        return symbols.first { $0.keys.contains(where: matches) }?.symbol ?? "folder.fill"
    }

    static func color(for name: String) -> Color {
        let hash = name.lowercased().unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return Color(hue: Double(hash % 360) / 360, saturation: 0.6, brightness: 0.9)
    }
}
