import Foundation
import Observation
import ScoreCore

/// Bundled scores plus the user's own scores, copied into Application Support/ImportedScores.
/// Imported files stay on the device (and its backup); they are never part of the repo or the IPA.
/// File access (iCloud download, reading, writing, listing) runs off the main actor; only the
/// published lists are updated on it.
@MainActor
@Observable
final class ScoreLibrary {
    private(set) var bundled: [ScoreFile] = ScoreFile.bundled()
    private(set) var imported: [ScoreFile] = []

    private let directory: URL

    init(directory: URL? = nil) {
        self.directory =
            directory
            ?? URL.applicationSupportDirectory.appending(path: "ImportedScores", directoryHint: .isDirectory)
        Task {
            await reload()
        }
    }

    func reload() async {
        let directory = directory
        imported = await Task.detached(priority: .userInitiated) { Self.scan(directory) }.value
    }

    /// Copies a file picked in the Files app (iCloud Drive or another provider) into the sandbox.
    /// Throws if the file can't be read, is too large or is not MusicXML.
    func importFile(at source: URL) async throws -> ScoreFile {
        let directory = directory
        let name = try await Task.detached(priority: .userInitiated) {
            try Self.copyIn(source, to: directory)
        }.value
        await reload()
        return imported.first { $0.url.lastPathComponent == name }
            ?? ScoreFile(
                id: "imported/\(name)", url: directory.appending(path: name), title: name,
                format: ScoreFormat(rawValue: (name as NSString).pathExtension) ?? .musicXML, isImported: true)
    }

    func delete(_ file: ScoreFile) async throws {
        guard file.isImported else {
            return
        }
        let url = file.url
        try await Task.detached(priority: .userInitiated) { try FileManager.default.removeItem(at: url) }.value
        await reload()
    }

    /// Runs off the main actor. The security scope and the coordinated read stay open until the
    /// bounded read has finished; coordination downloads files that are only in iCloud so far.
    nonisolated private static func copyIn(_ source: URL, to directory: URL) throws -> String {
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
        let data = try result.get()
        let format = try ScoreImport.format(of: data)
        if format == .musicXML {
            _ = try ScoreEngine.performance(of: ScoreImport.decodeMusicXML(data))
        }

        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let existing = Set((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
        let name = ScoreImport.storedName(original: source.lastPathComponent, format: format, existing: existing)
        try data.write(to: directory.appending(path: name), options: [.atomic, .completeFileProtection])
        return name
    }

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
                let name = url.deletingPathExtension().lastPathComponent
                var title = name
                if format == .musicXML, let handle = try? FileHandle(forReadingFrom: url) {
                    let head = (try? handle.read(upToCount: 64 * 1024)) ?? nil
                    try? handle.close()
                    title = head.flatMap { ScoreImport.title(ofMusicXML: ScoreImport.headText($0)) } ?? name
                }
                return ScoreFile(
                    id: "imported/\(url.lastPathComponent)", url: url, title: title, format: format, isImported: true)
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
