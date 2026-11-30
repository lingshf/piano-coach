import Compression
import Foundation
import Observation
import ScoreCore

/// A picked file that has been read and checked, waiting for its details ("Add score").
struct PendingImport: Identifiable, Sendable {
    let id = UUID()
    let originalName: String
    let musicXML: String
    let facts: ScoreFacts
}

/// Bundled scores plus the user's own scores, copied into Application Support/ImportedScores with their details
/// (`<name>.meta.json`, as on Windows); a compressed score is stored unpacked as MusicXML.
/// Imported files stay on the device (and its backup); they are never part of the repo or the IPA.
/// File access (iCloud download, reading, writing, listing) runs off the main actor; only the
/// published lists are updated on it.
@MainActor
@Observable
final class ScoreLibrary {
    private(set) var bundled: [ScoreFile] = ScoreFile.bundled()
    private(set) var imported: [ScoreFile] = []

    private let directory: URL

    /// Application Support/ImportedScores; UI tests (`-uiTestFreshData YES`) use one empty directory per launch.
    static let defaultDirectory: URL =
        UserDefaults.standard.bool(forKey: "uiTestFreshData")
        ? FileManager.default.temporaryDirectory.appending(path: "uitest-scores-\(UUID().uuidString)")
        : URL.applicationSupportDirectory.appending(path: "ImportedScores", directoryHint: .isDirectory)

    /// Directories swept in this run: once, at the first library, before any import can start.
    private static var swept: Set<URL> = []

    init(directory: URL? = nil) {
        let directory = directory ?? Self.defaultDirectory
        self.directory = directory
        let sweep = Self.swept.insert(directory).inserted
        Task {
            if sweep {
                await Task.detached(priority: .userInitiated) { ScoreImport.sweep(directory: directory) }.value
            }
            await reload()
        }
    }

    func reload() async {
        let directory = directory
        imported = await Task.detached(priority: .userInitiated) { Self.scan(directory) }.value
    }

    /// Reads a file picked in the Files app (iCloud Drive or another provider), checks that it is a score with
    /// notes to practise, and reads its details to prefill "Add score". A compressed score is unpacked.
    /// Throws if the file can't be read, is too large or is not MusicXML.
    func prepare(_ source: URL) async throws -> PendingImport {
        try await Task.detached(priority: .userInitiated) { try Self.read(source) }.value
    }

    /// Imports a prepared score with its details, all or nothing (`ScoreImport.store`).
    func add(_ pending: PendingImport, meta: ScoreMeta) async throws -> ScoreFile {
        let directory = directory
        let name = try await Task.detached(priority: .userInitiated) {
            try ScoreImport.store(
                directory: directory, originalName: pending.originalName, format: .musicXML,
                data: Data(pending.musicXML.utf8), meta: meta, options: .completeFileProtection)
        }.value
        await reload()
        return imported.first { $0.url.lastPathComponent == name }
            ?? ScoreFile(
                id: "imported/\(name)", url: directory.appending(path: name), title: name, format: .musicXML,
                isImported: true)
    }

    /// Removes the score and its details.
    func delete(_ file: ScoreFile) async throws {
        guard file.isImported else {
            return
        }
        let url = file.url
        try await Task.detached(priority: .userInitiated) {
            try FileManager.default.removeItem(at: url)
            let sidecar = url.deletingLastPathComponent().appending(path: ScoreMeta.name(for: url.lastPathComponent))
            try? FileManager.default.removeItem(at: sidecar)
        }.value
        await reload()
    }

    /// Runs off the main actor. The security scope and the coordinated read stay open until the
    /// bounded read has finished; coordination downloads files that are only in iCloud so far.
    nonisolated private static func read(_ source: URL) throws -> PendingImport {
        let scoped = source.startAccessingSecurityScopedResource()
        defer {
            if scoped {
                source.stopAccessingSecurityScopedResource()
            }
        }
        var coordinationError: NSError?
        var result: Result<Data, Error> = .failure(CocoaError(.fileReadUnknown))
        NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &coordinationError) { url in
            result = Result { try ScoreImport.readBounded(from: url) }
        }
        if let coordinationError {
            throw coordinationError
        }
        return try check(result.get(), name: source.lastPathComponent)
    }

    /// The text of a score file: MusicXML, or unpacked from .mxl, that R8 reads (`ScoreEngine.performance`).
    nonisolated static func check(_ data: Data, name: String) throws -> PendingImport {
        let text =
            switch try ScoreImport.format(of: data) {
            case .musicXML: try ScoreImport.decodeMusicXML(data)
            case .compressed: try ScoreImport.unpackMXL(data, inflate: inflate)
            }
        guard let performance = try ScoreEngine.performance(of: text), !performance.events(.both).isEmpty else {
            throw ScoreLoadError.noNotes
        }
        return PendingImport(originalName: name, musicXML: text, facts: ScoreFacts.read(musicXML: text))
    }

    /// Raw DEFLATE (zip method 8) with the system's decoder.
    nonisolated private static func inflate(_ raw: Data, size: Int) throws -> Data {
        guard size > 0 else {
            return Data()
        }
        var out = Data(count: size)
        let written = out.withUnsafeMutableBytes { dst in
            raw.withUnsafeBytes { src in
                compression_decode_buffer(
                    dst.bindMemory(to: UInt8.self).baseAddress!, size, src.bindMemory(to: UInt8.self).baseAddress!,
                    raw.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written == size else {
            throw ScoreImportError.notMusicXML
        }
        return out
    }

    /// Each score with the details given on import (none for an older import) and the facts of its file.
    nonisolated private static func scan(_ directory: URL) -> [ScoreFile] {
        let urls =
            (try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        return
            urls
            .compactMap { url -> ScoreFile? in
                guard let format = ScoreFormat(rawValue: url.pathExtension.lowercased()) else {
                    return nil
                }
                let meta =
                    (try? Data(contentsOf: directory.appending(path: ScoreMeta.name(for: url.lastPathComponent))))
                    .flatMap(ScoreMeta.decode)
                let facts =
                    format == .musicXML
                    ? (try? ScoreImport.decodeMusicXML(ScoreImport.readBounded(from: url))).map {
                        ScoreFacts.read(musicXML: $0)
                    } : nil
                let id = "imported/\(url.lastPathComponent)"
                let piece = ScoreMeta.piece(
                    id: id, meta: meta, facts: facts, fileName: url.deletingPathExtension().lastPathComponent)
                return ScoreFile(
                    id: id, url: url, title: piece.title.inLanguage(chinese: ScoreFile.chinese), format: format,
                    isImported: true, piece: piece)
            }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
}

extension ScoreImportError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .empty: String(localized: "The file is empty.")
        case .tooLarge: String(localized: "The file is larger than 20 MB.")
        case .notMusicXML:
            String(localized: "This is not a MusicXML (.musicxml, .xml) or compressed MusicXML (.mxl) file.")
        }
    }
}
