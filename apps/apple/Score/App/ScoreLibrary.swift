import Foundation
import Observation
import ScoreCore

/// Bundled scores plus the user's own scores, copied into Application Support/ImportedScores.
/// Imported files stay on the device (and its backup); they are never part of the repo or the IPA.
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
        reload()
    }

    func reload() {
        let urls =
            (try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        imported =
            urls
            .compactMap { url in
                guard let format = ScoreFormat(rawValue: url.pathExtension.lowercased()) else {
                    return nil
                }
                let name = url.deletingPathExtension().lastPathComponent
                var title = name
                if format == .musicXML, let text = try? String(contentsOf: url, encoding: .utf8) {
                    title = ScoreImport.title(ofMusicXML: text) ?? name
                }
                return ScoreFile(
                    id: "imported/\(url.lastPathComponent)", url: url, title: title, format: format, isImported: true)
            }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// Copies a file picked in the Files app (iCloud Drive or another provider) into the sandbox.
    /// Returns the new entry; throws if the file can't be read or is not MusicXML.
    @discardableResult
    func importFile(at source: URL) throws -> ScoreFile {
        let scoped = source.startAccessingSecurityScopedResource()
        defer {
            if scoped {
                source.stopAccessingSecurityScopedResource()
            }
        }
        // Coordinated reading downloads files that are only in iCloud so far.
        var coordinationError: NSError?
        var result: Result<Data, Error> = .failure(CocoaError(.fileReadUnknown))
        NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &coordinationError) { url in
            result = Result { try Data(contentsOf: url) }
        }
        if let coordinationError {
            throw coordinationError
        }
        let data = try result.get()
        let format = try ScoreImport.format(of: data)

        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let existing = Set((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
        let name = ScoreImport.storedName(original: source.lastPathComponent, format: format, existing: existing)
        let destination = directory.appending(path: name)
        try data.write(to: destination, options: [.atomic, .completeFileProtection])
        reload()
        return imported.first { $0.url.lastPathComponent == name }
            ?? ScoreFile(id: "imported/\(name)", url: destination, title: name, format: format, isImported: true)
    }

    func delete(_ file: ScoreFile) throws {
        guard file.isImported else {
            return
        }
        try FileManager.default.removeItem(at: file.url)
        reload()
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
