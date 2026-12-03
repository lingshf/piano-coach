import Foundation

/// The finger numbers the player set, by piece id and note index (docs/fingering.md "Your own marks").
/// Finger 0 shows no finger on that note; a note without a mark shows the default (score or suggestion).
public struct FingerMarks: Sendable, Equatable {
    public static let version = 1

    public private(set) var pieces: [String: [Int: FingerMark]] = [:]

    public init(pieces: [String: [Int: FingerMark]] = [:]) {
        self.pieces = pieces.filter { !$0.value.isEmpty }
    }

    public func marks(for piece: String) -> [Int: FingerMark] { pieces[piece] ?? [:] }

    /// Sets `finger` (1–5, or 0 for no finger) on note `index` of `piece`, or removes the mark when `nil`
    /// (back to the default).
    public mutating func set(_ finger: Int?, piece: String, index: Int, pitch: String) {
        if let finger, (0...5).contains(finger) {
            pieces[piece, default: [:]][index] = FingerMark(pitch: pitch, finger: finger)
        } else {
            pieces[piece]?[index] = nil
            if pieces[piece]?.isEmpty == true { pieces[piece] = nil }
        }
    }

    /// `{"version":1,"pieces":{"<piece>":{"<index>":{"finger":2,"pitch":"C4"}}}}`.
    public func encoded() throws -> Data {
        let file = File(
            version: Self.version,
            pieces: pieces.mapValues { marks in
                Dictionary(uniqueKeysWithValues: marks.map { (String($0.key), $0.value) })
            })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(file)
    }

    /// The marks in `data`; throws `FingerMarksError.unreadable` if it is not a marks file of this version.
    /// Single marks that make no sense (a bad index, pitch or finger) are skipped.
    public static func decode(_ data: Data) throws -> FingerMarks {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            (object["version"] as? NSNumber)?.intValue == version,
            let pieces = object["pieces"] as? [String: Any]
        else {
            throw FingerMarksError.unreadable
        }
        var result: [String: [Int: FingerMark]] = [:]
        for (piece, value) in pieces {
            guard let notes = value as? [String: Any] else { throw FingerMarksError.unreadable }
            for (key, value) in notes {
                guard let index = Int(key), index >= 0, let mark = value as? [String: Any],
                    let pitch = mark["pitch"] as? String, !pitch.isEmpty,
                    let finger = (mark["finger"] as? NSNumber)?.intValue, (0...5).contains(finger)
                else { continue }
                result[piece, default: [:]][index] = FingerMark(pitch: pitch, finger: finger)
            }
        }
        return FingerMarks(pieces: result)
    }

    private struct File: Encodable {
        var version: Int
        var pieces: [String: [String: FingerMark]]
    }
}

public enum FingerMarksError: Error, Equatable {
    /// The file is not a marks file; it could not be moved aside, so it is left as it is.
    case unreadable
    /// The file is not a marks file; it was renamed to `keptAs` and a new one may be written.
    case setAside(keptAs: String)
}

/// `marks.json`. Saves write a whole new file that atomically replaces the old one. An unreadable file is
/// renamed to `marks.json.unreadable` (or `.unreadable-N` if taken), never silently overwritten.
public struct FingerMarksFile: Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    /// The saved marks; none if there is no file yet.
    public func load() throws -> FingerMarks {
        guard FileManager.default.fileExists(atPath: url.path) else { return FingerMarks() }
        let data = try Data(contentsOf: url)
        do {
            return try FingerMarks.decode(data)
        } catch {
            let directory = url.deletingLastPathComponent()
            let existing = Set((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
            var aside = "\(url.lastPathComponent).unreadable"
            var n = 1
            while existing.contains(aside) {
                aside = "\(url.lastPathComponent).unreadable-\(n)"
                n += 1
            }
            do {
                try FileManager.default.moveItem(at: url, to: directory.appendingPathComponent(aside))
            } catch {
                throw FingerMarksError.unreadable
            }
            throw FingerMarksError.setAside(keptAs: aside)
        }
    }

    public func save(_ marks: FingerMarks) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try marks.encoded().write(to: url, options: .atomic)
    }
}
