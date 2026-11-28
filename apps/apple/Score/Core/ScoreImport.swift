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
        let text: String
        do {
            text = try decodeMusicXML(data)
        } catch {
            throw ScoreImportError.notMusicXML
        }
        if text.contains("<score-partwise") || text.contains("<score-timewise") {
            return .musicXML
        }
        throw ScoreImportError.notMusicXML
    }

    /// The one decoder for uncompressed MusicXML, used by the import check, the loader and the list:
    /// UTF-8 (with or without BOM) or UTF-16 with a BOM, strictly. The XML declaration is rewritten to
    /// UTF-8 because the text is handed to Verovio as a UTF-8 C string.
    public static func decodeMusicXML(_ data: Data) throws -> String {
        let text: String?
        if data.starts(with: [0xFF, 0xFE]) {
            text = String(data: data.dropFirst(2), encoding: .utf16LittleEndian)
        } else if data.starts(with: [0xFE, 0xFF]) {
            text = String(data: data.dropFirst(2), encoding: .utf16BigEndian)
        } else if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            text = String(data: data.dropFirst(3), encoding: .utf8)
        } else {
            text = String(data: data, encoding: .utf8)
        }
        guard let text, !text.contains("\u{0}") else {
            throw ScoreImportError.notMusicXML
        }
        return utf8Declaration(text)
    }

    /// The start of a file, decoded leniently, to show a title without reading the whole file.
    public static func headText(_ data: Data) -> String {
        if data.starts(with: [0xFF, 0xFE]) {
            return String(data: data.dropFirst(2).prefix((data.count - 2) & ~1), encoding: .utf16LittleEndian) ?? ""
        }
        if data.starts(with: [0xFE, 0xFF]) {
            return String(data: data.dropFirst(2).prefix((data.count - 2) & ~1), encoding: .utf16BigEndian) ?? ""
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// Reads at most `maxBytes` from `url`, throwing `tooLarge` as soon as more is available,
    /// so a huge file is never loaded into memory.
    public static func readBounded(from url: URL, limit: Int = maxBytes) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer {
            try? handle.close()
        }
        let data = try handle.read(upToCount: limit + 1) ?? Data()
        guard data.count <= limit else {
            throw ScoreImportError.tooLarge
        }
        return data
    }

    private static func utf8Declaration(_ text: String) -> String {
        guard text.hasPrefix("<?xml"), let end = text.range(of: "?>") else {
            return text
        }
        let declaration = String(text[..<end.upperBound])
        let fixed = declaration.replacingOccurrences(
            of: #"encoding\s*=\s*["'][^"']*["']"#, with: #"encoding="UTF-8""#, options: .regularExpression)
        return fixed + text[end.upperBound...]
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
