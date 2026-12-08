import Foundation
import LibraryKit

public enum CueResolution: Equatable {
    case measured(LibraryEntry)       // exactly one known file
    case ambiguous(Int)               // several files share this name: don't guess
    case unknown
    public static func == (a: CueResolution, b: CueResolution) -> Bool {
        switch (a, b) {
        case (.measured(let x), .measured(let y)): return x.path == y.path
        case (.ambiguous(let x), .ambiguous(let y)): return x == y
        case (.unknown, .unknown): return true
        default: return false
        }
    }
}

public enum CueResolver {
    /// Path first (exact), then a unique file-name match. Never guesses between files with the same name.
    public static func resolve(_ cue: CueEvent, in lib: LoudnessLibrary) -> CueResolution {
        if let p = cue.filePath, let e = lib.entry(forPath: p) { return .measured(e) }
        let hits = lib.entries(matchingName: cue.name)
        if hits.count == 1 { return .measured(hits[0]) }
        if hits.count > 1 {
            // same name in several folders: if they all measure the same (within 0.5 LU) any one is right
            let l = hits.map(\.lufs)
            if let lo = l.min(), let hi = l.max(), hi - lo <= 0.5 { return .measured(hits[0]) }
            return .ambiguous(hits.count)
        }
        return .unknown
    }
}
