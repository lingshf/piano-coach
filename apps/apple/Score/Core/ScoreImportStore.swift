import Foundation

#if canImport(FoundationXML)
    import FoundationXML
#endif

/// Saving an import all or nothing, and reading a compressed (.mxl) score.
extension ScoreImport {
    public enum StoreError: Error, Equatable, Sendable {
        /// The level is 1…6 or nil (未分级 Unrated).
        case invalidLevel
        /// No free name after many tries (other imports kept taking them).
        case noFreeName
    }

    /// Saves an imported score in `directory` as `storedName(original:)` and returns that name. The content is
    /// written to a temporary file that is never listed as a score, then the sidecar is committed (never over an
    /// existing file), and only then the score is moved into place (never over an existing file). If another
    /// import takes the name meanwhile, the next free one is tried; any other failure removes both, so there is
    /// never a score without its details or details without a score. `sweep` clears what an interrupted import
    /// left.
    public static func store(
        directory: URL, originalName: String, format: ScoreFormat, data: Data, meta: ScoreMeta?,
        options: Data.WritingOptions = []
    ) throws -> String {
        try store(
            directory: directory, originalName: originalName, format: format, data: data, meta: meta, options: options,
            moveScore: FileManager.default.moveItem)
    }

    /// `moveScore` lets tests make the last step fail.
    static func store(
        directory: URL, originalName: String, format: ScoreFormat, data: Data, meta: ScoreMeta?,
        options: Data.WritingOptions, moveScore: (URL, URL) throws -> Void
    ) throws -> String {
        if let level = meta?.level, !(1...6).contains(level) {
            throw StoreError.invalidLevel
        }
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let partial = directory.appending(path: "~import-\(UUID().uuidString).partial")
        do {
            try data.write(to: partial, options: options.union(.withoutOverwriting))
            for _ in 0..<20 {
                let name = storedName(original: originalName, format: format, existing: try taken(in: directory))
                let target = directory.appending(path: name)
                let sidecarURL = directory.appending(path: ScoreMeta.name(for: name))
                var sidecar: URL?
                do {
                    if let meta {
                        try commit(meta, to: sidecarURL, options: options)
                        sidecar = sidecarURL
                    }
                    try moveScore(partial, target)
                    return name
                } catch {
                    if let sidecar {
                        try? fm.removeItem(at: sidecar)
                    }
                    // Another import took the name (its score or its details): try the next free one.
                    let lost =
                        fm.fileExists(atPath: target.path)
                        || (meta != nil && sidecar == nil && fm.fileExists(atPath: sidecarURL.path))
                        || Self.contended(error)
                    if !lost {
                        throw error
                    }
                }
            }
            throw StoreError.noFreeName
        } catch {
            try? fm.removeItem(at: partial)
            throw error
        }
    }

    /// Removes what an interrupted import left in `directory`: temporary files and a sidecar whose score was
    /// never committed. Scores are kept (older imports have no sidecar). Returns the names removed.
    @discardableResult
    public static func sweep(directory: URL) -> [String] {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: directory.path) else {
            return []
        }
        let present = Set(names)
        var removed: [String] = []
        for name in names {
            let junk: Bool
            if name.hasSuffix(".partial") {
                junk = (name.hasPrefix("~import-") || name.contains(ScoreMeta.suffix + "."))
            } else if name.hasSuffix(ScoreMeta.suffix) {
                let base = String(name.dropLast(ScoreMeta.suffix.count))
                junk = !ScoreFormat.allCases.contains { present.contains("\(base).\($0.rawValue)") }
            } else {
                junk = false
            }
            if junk, (try? fm.removeItem(at: directory.appending(path: name))) != nil {
                removed.append(name)
            }
        }
        return removed
    }

    /// The names in use: every file, and the score names of every sidecar (one being imported reserves its
    /// score's name).
    private static func taken(in directory: URL) throws -> Set<String> {
        var names = Set<String>()
        for name in try FileManager.default.contentsOfDirectory(atPath: directory.path) {
            names.insert(name)
            if name.hasSuffix(ScoreMeta.suffix) {
                let base = String(name.dropLast(ScoreMeta.suffix.count))
                for format in ScoreFormat.allCases {
                    names.insert("\(base).\(format.rawValue)")
                }
            }
        }
        return names
    }

    private static func commit(_ meta: ScoreMeta, to url: URL, options: Data.WritingOptions) throws {
        let partial = url.deletingLastPathComponent()
            .appending(path: "\(url.lastPathComponent).\(UUID().uuidString).partial")
        defer { try? FileManager.default.removeItem(at: partial) }
        try meta.encoded().write(to: partial, options: options.union(.withoutOverwriting))
        // A hard link never replaces an existing file, so of two imports racing for a name only one gets it
        // (a move checks and then renames, and the rename can overwrite the other's details).
        // On Windows (local core tests) linking needs a privilege, and a move there never replaces a file.
        #if os(Windows)
            try FileManager.default.moveItem(at: partial, to: url)
        #else
            try FileManager.default.linkItem(at: partial, to: url)
        #endif
    }

    /// Losing a name to another import shows up as "exists" or, mid-race on Linux, "no such file"; the
    /// temporary files are this import's own, so neither means anything else.
    private static func contended(_ error: Error) -> Bool {
        guard let code = (error as? CocoaError)?.code else {
            return false
        }
        return [.fileWriteFileExists, .fileReadNoSuchFile, .fileNoSuchFile].contains(code)
    }

    /// The MusicXML in a compressed (.mxl) score: the root file named in META-INF/container.xml, else the first
    /// .musicxml or .xml outside META-INF. `inflate` expands raw DEFLATE data to the given size (the app passes
    /// the system's; stored entries need none). Zip64 and encrypted archives are refused.
    public static func unpackMXL(_ data: Data, inflate: (Data, Int) throws -> Data) throws -> String {
        let bytes = [UInt8](data)
        let entries = try zipEntries(bytes)
        func read(_ entry: ZipEntry) throws -> Data {
            guard entry.size <= maxUnpackedBytes else { throw ScoreImportError.tooLarge }
            let local = entry.localOffset
            guard local + 30 <= bytes.count, u32(bytes, local) == 0x0403_4B50 else {
                throw ScoreImportError.notMusicXML
            }
            let start = local + 30 + Int(u16(bytes, local + 26)) + Int(u16(bytes, local + 28))
            guard start + entry.compressedSize <= bytes.count else { throw ScoreImportError.notMusicXML }
            let raw = data.subdata(in: data.startIndex + start..<data.startIndex + start + entry.compressedSize)
            let out: Data
            switch entry.method {
            case 0: out = raw
            case 8: out = try inflate(raw, entry.size)
            default: throw ScoreImportError.notMusicXML
            }
            guard out.count == entry.size else { throw ScoreImportError.notMusicXML }
            return out
        }
        var path: String?
        if let container = entries.first(where: { $0.name == "META-INF/container.xml" }),
            let root = XMLNode.parse(try read(container))
        {
            path = root.descendants("rootfile").first?.attributes["full-path"]
        }
        let lower = { (name: String) in name.lowercased() }
        let entry =
            entries.first { $0.name == path }
            ?? entries.first {
                !$0.name.hasPrefix("META-INF/")
                    && (lower($0.name).hasSuffix(".musicxml") || lower($0.name).hasSuffix(".xml"))
            }
        guard let entry else {
            throw ScoreImportError.notMusicXML
        }
        let text = try decodeMusicXML(try read(entry))
        guard text.contains("<score-partwise") || text.contains("<score-timewise") else {
            throw ScoreImportError.notMusicXML
        }
        return text
    }

    private struct ZipEntry {
        var name: String
        var method: Int
        var compressedSize: Int
        var size: Int
        var localOffset: Int
    }

    /// Unpacked MusicXML larger than this is refused.
    static let maxUnpackedBytes = 4 * maxBytes

    private static func zipEntries(_ bytes: [UInt8]) throws -> [ZipEntry] {
        // The end-of-central-directory record is in the last 22 + 65535 bytes.
        guard bytes.count >= 22,
            let end = stride(from: bytes.count - 22, through: max(0, bytes.count - 22 - 65_535), by: -1)
                .first(where: { u32(bytes, $0) == 0x0605_4B50 })
        else {
            throw ScoreImportError.notMusicXML
        }
        let count = Int(u16(bytes, end + 10))
        var at = Int(u32(bytes, end + 16))
        var entries: [ZipEntry] = []
        for _ in 0..<count {
            guard at + 46 <= bytes.count, u32(bytes, at) == 0x0201_4B50 else { throw ScoreImportError.notMusicXML }
            let flags = u16(bytes, at + 8)
            let compressed = u32(bytes, at + 20)
            let size = u32(bytes, at + 24)
            let nameLength = Int(u16(bytes, at + 28))
            guard flags & 1 == 0, compressed != 0xFFFF_FFFF, size != 0xFFFF_FFFF, at + 46 + nameLength <= bytes.count
            else {
                throw ScoreImportError.notMusicXML
            }
            let name = String(decoding: bytes[at + 46..<at + 46 + nameLength], as: UTF8.self)
            entries.append(
                ZipEntry(
                    name: name, method: Int(u16(bytes, at + 10)), compressedSize: Int(compressed), size: Int(size),
                    localOffset: Int(u32(bytes, at + 42))))
            at += 46 + nameLength + Int(u16(bytes, at + 30)) + Int(u16(bytes, at + 32))
        }
        return entries
    }

    private static func u16(_ b: [UInt8], _ i: Int) -> UInt16 {
        guard i + 2 <= b.count else { return 0 }
        return UInt16(b[i]) | UInt16(b[i + 1]) << 8
    }

    private static func u32(_ b: [UInt8], _ i: Int) -> UInt32 {
        guard i + 4 <= b.count else { return 0 }
        return UInt32(b[i]) | UInt32(b[i + 1]) << 8 | UInt32(b[i + 2]) << 16 | UInt32(b[i + 3]) << 24
    }
}
