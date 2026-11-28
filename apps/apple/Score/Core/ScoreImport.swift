import Foundation

/// The two MusicXML file forms the app reads.
public enum ScoreFormat: String, Sendable, CaseIterable {
    /// Uncompressed MusicXML (`.musicxml`, `.xml`).
    case musicXML = "musicxml"
    /// Compressed MusicXML (`.mxl`, a zip archive).
    case compressed = "mxl"
}

public enum ScoreImportError: Error, Equatable, Sendable {
    case empty
    case tooLarge
    case notMusicXML
}

/// Rules for user-imported scores: what is accepted and how the sandbox copy is named.
/// Platform-free so they are unit tested; the app only does the file access.
public enum ScoreImport {
    public static let maxBytes = 20 * 1024 * 1024

    /// Checks the content, not the file extension, so renamed or mislabelled files are handled.
    public static func format(of data: Data) throws -> ScoreFormat {
        guard !data.isEmpty else { throw ScoreImportError.empty }
        guard data.count <= maxBytes else { throw ScoreImportError.tooLarge }
        if data.starts(with: [0x50, 0x4B, 0x03, 0x04]) {
            return .compressed
        }
        let head = data.prefix(8192)
        let isUTF16 = head.starts(with: [0xFF, 0xFE]) || head.starts(with: [0xFE, 0xFF])
        let text =
            isUTF16
            ? (String(data: head.prefix(head.count & ~1), encoding: .utf16) ?? "")
            : String(decoding: head, as: UTF8.self)
        if text.contains("<score-partwise") || text.contains("<score-timewise") {
            return .musicXML
        }
        throw ScoreImportError.notMusicXML
    }

    /// A safe file name for the sandbox copy: the original base name without path or control
    /// characters, the extension of the detected format, and " 2", " 3"… if the name is taken.
    public static func storedName(original: String, format: ScoreFormat, existing: Set<String>) -> String {
        let last = original.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? ""
        var base = last
        if let dot = base.lastIndex(of: "."), dot != base.startIndex {
            base = String(base[..<dot])
        }
        base = String(base.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) && $0 != ":" })
        base = base.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ".")))
        if base.isEmpty {
            base = "Score"
        }
        base = String(base.prefix(100))
        let taken = Set(existing.map { $0.lowercased() })
        var name = "\(base).\(format.rawValue)"
        var copy = 2
        while taken.contains(name.lowercased()) {
            name = "\(base) \(copy).\(format.rawValue)"
            copy += 1
        }
        return name
    }

    /// The title written in an uncompressed MusicXML file, if any.
    public static func title(ofMusicXML text: String) -> String? {
        for tag in ["work-title", "movement-title"] {
            if let start = text.range(of: "<\(tag)>"),
                let end = text.range(of: "</\(tag)>", range: start.upperBound..<text.endIndex)
            {
                let title = text[start.upperBound..<end.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
                if !title.isEmpty {
                    return title
                }
            }
        }
        return nil
    }
}
