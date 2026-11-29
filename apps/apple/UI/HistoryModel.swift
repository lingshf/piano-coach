import Foundation
import Observation
import Practice

/// The practice history the app shows (R4.4). Kept only in `Application Support/History/history.json`,
/// which is excluded from device backups; it is never uploaded or synced. File access runs off the main
/// actor, one operation at a time in order; the rules (what is kept, early removals) are `HistoryBook`'s.
@MainActor
@Observable
final class HistoryModel {
    private(set) var book = HistoryBook()
    /// Shown once to the player, e.g. when the saved history could not be read.
    var error: String?

    var entries: [HistoryEntry] { book.entries }

    @ObservationIgnored private let file: HistoryFile
    @ObservationIgnored private var lastIO: Task<Void, Never>?

    init(directory: URL? = nil) {
        let directory =
            directory ?? URL.applicationSupportDirectory.appending(path: "History", directoryHint: .isDirectory)
        file = HistoryFile(url: directory.appending(path: "history.json"))
        let file = file
        enqueue { [weak self] in
            let result = await Task.detached(priority: .userInitiated) { () -> Result<[HistoryEntry], Error> in
                Self.excludeFromBackup(directory)
                return Result { try file.load() }
            }.value
            self?.finishLoading(result)
        }
    }

    func add(_ entry: HistoryEntry) {
        book.add(entry)
        save()
    }

    func delete(id: String) {
        book.delete(id: id)
        save()
    }

    func clear(scoreId: String) {
        guard book.state == .loading || book.entries.contains(where: { $0.scoreId == scoreId }) else { return }
        book.clear(scoreId: scoreId)
        save()
    }

    func clearAll() {
        book.clearAll()
        save()
    }

    private func finishLoading(_ result: Result<[HistoryEntry], Error>) {
        let needsSave: Bool
        switch result {
        case .success(let saved):
            needsSave = book.loaded(saved)
        case .failure(HistoryFileError.setAside(let keptAs)):
            needsSave = book.loadFailed(setAside: true)
            error = String(
                localized: "The practice history could not be read. It was kept as \(keptAs) and a new one started.")
        case .failure:
            needsSave = book.loadFailed(setAside: false)
            error = String(localized: "The practice history could not be read. New sessions are shown but not saved.")
        }
        if needsSave { save() }
    }

    /// Writes the current entries after any earlier file operation; nothing is written before the
    /// saved history has been read (or set aside).
    private func save() {
        enqueue { [weak self] in
            guard let self, self.book.canSave else { return }
            let file = self.file
            let entries = self.book.entries
            let failure = await Task.detached(priority: .utility) { () -> String? in
                do {
                    try file.save(entries)
                    return nil
                } catch {
                    return error.localizedDescription
                }
            }.value
            if let failure {
                self.error = String(localized: "Could not save the practice history: \(failure)")
            }
        }
    }

    private func enqueue(_ operation: @escaping @MainActor () async -> Void) {
        let previous = lastIO
        lastIO = Task {
            await previous?.value
            await operation()
        }
    }

    /// The history stays on this device: not in iCloud or device backups.
    nonisolated private static func excludeFromBackup(_ directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var url = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }
}
