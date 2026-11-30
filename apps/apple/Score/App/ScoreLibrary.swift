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
    /// Pieces from a local lingshf/scores checkout (`PrivateLibrary`), read in place from the folder chosen in
    /// Files; never copied into the app.
    private(set) var privatePieces: [ScoreFile] = []
    /// The chosen checkout's folder name, nil when none is chosen.
    private(set) var privateFolder: String?
    /// Why the checkout could not be read, shown under the folder.
    private(set) var privateError: String?

    private let directory: URL
    /// The checkout whose security scope stays open while its pieces are listed, so they can be read.
    private var privateRoot: URL?

    private static let privateBookmarkKey = "privateScoresBookmark"
    #if targetEnvironment(macCatalyst)
        private static let bookmarkCreation: URL.BookmarkCreationOptions = .withSecurityScope
        private static let bookmarkResolution: URL.BookmarkResolutionOptions = .withSecurityScope
    #else
        private static let bookmarkCreation: URL.BookmarkCreationOptions = []
        private static let bookmarkResolution: URL.BookmarkResolutionOptions = []
    #endif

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
            await openSavedPrivateFolder()
        }
    }

    /// Uses `folder` (picked in Files) as the lingshf/scores checkout and remembers it.
    func choosePrivateFolder(_ folder: URL) async {
        let scoped = folder.startAccessingSecurityScopedResource()
        do {
            let bookmark = try Self.bookmark(folder)
            UserDefaults.standard.set(bookmark, forKey: Self.privateBookmarkKey)
        } catch {
            privateError = error.localizedDescription
        }
        await openPrivate(folder, scoped: scoped)
    }

    /// Stops reading the checkout; its pieces leave the library (their history stays).
    func forgetPrivateFolder() {
        UserDefaults.standard.removeObject(forKey: Self.privateBookmarkKey)
        closePrivate()
        privateFolder = nil
        privateError = nil
    }

    private func openSavedPrivateFolder() async {
        if UserDefaults.standard.bool(forKey: "uiTestPrivateScores") {
            await openPrivate(Self.standInCheckout(), scoped: false)
            return
        }
        guard let bookmark = UserDefaults.standard.data(forKey: Self.privateBookmarkKey) else {
            return
        }
        var stale = false
        do {
            let folder: URL
            do {
                folder = try URL(
                    resolvingBookmarkData: bookmark, options: Self.bookmarkResolution, relativeTo: nil,
                    bookmarkDataIsStale: &stale)
            } catch  where !Self.bookmarkResolution.isEmpty {
                folder = try URL(
                    resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
            }
            let scoped = folder.startAccessingSecurityScopedResource()
            if stale, let fresh = try? Self.bookmark(folder) {
                UserDefaults.standard.set(fresh, forKey: Self.privateBookmarkKey)
            }
            await openPrivate(folder, scoped: scoped)
        } catch {
            privateFolder = String(localized: "Private scores")
            privateError = error.localizedDescription
        }
    }

    /// A security-scoped bookmark on Mac (a plain one if the app is not sandboxed and that fails).
    private static func bookmark(_ folder: URL) throws -> Data {
        do {
            return try folder.bookmarkData(
                options: bookmarkCreation, includingResourceValuesForKeys: nil, relativeTo: nil)
        } catch  where !bookmarkCreation.isEmpty {
            return try folder.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        }
    }

    private func openPrivate(_ folder: URL, scoped: Bool) async {
        closePrivate()
        if scoped {
            privateRoot = folder
        }
        privateFolder = folder.lastPathComponent
        privateError = nil
        guard let shared = ScoreFile.catalog else {
            return
        }
        let builtIn = Set(bundled.compactMap { $0.piece?.id })
        do {
            let pieces = try await Task.detached(priority: .userInitiated) {
                var result: Result<[PrivatePiece], Error> = .success([])
                var coordinationError: NSError?
                NSFileCoordinator().coordinate(readingItemAt: folder, options: [], error: &coordinationError) { url in
                    result = Result { try PrivateLibrary.load(root: url, shared: shared, builtInIds: builtIn) }
                }
                if let coordinationError {
                    throw coordinationError
                }
                return try result.get()
            }.value
            privatePieces = pieces.compactMap(ScoreFile.init(private:))
        } catch {
            privateError = (error as? PrivateLibraryError)?.message ?? error.localizedDescription
        }
    }

    private func closePrivate() {
        privateRoot?.stopAccessingSecurityScopedResource()
        privateRoot = nil
        privatePieces = []
    }

    /// UI tests (`-uiTestPrivateScores YES`): a checkout in the temporary folder with the app's levels and tags and
    /// one private piece, as a real lingshf/scores checkout would have.
    private static func standInCheckout() -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: "uitest-private-scores")
        try? FileManager.default.removeItem(at: root)
        try? FileManager.default.createDirectory(
            at: root.appending(path: "scores"), withIntermediateDirectories: true)
        guard let catalogURL = Bundle.main.url(forResource: "catalog", withExtension: "json", subdirectory: "library"),
            let score = Bundle.main.url(forResource: "twinkle", withExtension: "musicxml", subdirectory: "scores"),
            var catalog = (try? JSONSerialization.jsonObject(with: Data(contentsOf: catalogURL))) as? [String: Any]
        else {
            return root
        }
        catalog["pieces"] = [
            [
                "id": "castle-in-the-sky",
                "title": ["zh": "天空之城", "en": "Castle in the Sky", "pinyin": "tian kong zhi cheng"],
                "composer": ["zh": "久石让", "en": "Joe Hisaishi", "pinyin": "jiu shi rang"],
                "level": 3, "tags": ["modern"], "key": "C major", "metre": "4/4", "durationSeconds": 30,
                "source": "private", "file": "scores/castle-in-the-sky.musicxml",
                "licence": ["name": "All rights reserved (personal copy)", "url": ""],
                "attribution": "Joe Hisaishi, Castle in the Sky · personal copy",
            ] as [String: Any]
        ]
        try? JSONSerialization.data(withJSONObject: catalog).write(to: root.appending(path: PrivateLibrary.catalogFile))
        try? FileManager.default.copyItem(at: score, to: root.appending(path: "scores/castle-in-the-sky.musicxml"))
        return root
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

extension PrivateLibraryError {
    var message: String {
        switch self {
        case .unreadable:
            String(localized: "This folder has no readable catalog.json. Choose your lingshf/scores checkout.")
        case .vocabulary:
            String(
                localized:
                    "The catalog's levels and tags differ from the app's library. Update the app or the checkout.")
        case .piece(let id):
            String(localized: "The piece \(id) must be marked private, have its own id and a file inside the folder.")
        }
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
