import Foundation
import Observation
import Practice

/// One profile's practice history (R4.4, D11). Kept only in `Application Support/History/history-<id>.json`,
/// whose directory is excluded from device backups; it is never uploaded or synced. File access runs off the main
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

    @ObservationIgnored private var retired = false
    /// Why the latest write failed; `nil` after one succeeds.
    @ObservationIgnored private var saveFailure: String?

    init(url: URL) {
        file = HistoryFile(url: url, protect: Self.excludeFromBackup)
        let file = file
        enqueue { [weak self] in
            let result = await Task.detached(priority: .userInitiated) { () -> Result<[HistoryEntry], Error> in
                Result { try file.load() }
            }.value
            self?.finishLoading(result)
        }
    }

    /// The app-private directory with the profiles and their histories.
    static var directory: URL {
        URL.applicationSupportDirectory.appending(path: "History", directoryHint: .isDirectory)
    }

    /// Waits for this history's pending reads and writes; nothing is written to its file afterwards,
    /// so the file can be deleted (with its profile).
    func retire() async {
        enqueue { [weak self] in self?.retired = true }
        await lastIO?.value
    }

    func add(_ entry: HistoryEntry) {
        book.add(entry)
        save()
    }

    func delete(id: String) {
        book.delete(id: id)
        save()
    }

    @discardableResult
    func clear(scoreId: String) -> Bool {
        guard book.state == .loading || book.entries.contains(where: { $0.scoreId == scoreId }) else { return false }
        book.clear(scoreId: scoreId)
        save()
        return true
    }

    /// Clears a score's entries and waits for the result: `nil` once they are gone from the file, else
    /// why they are not (the history could not be read or saved).
    func clearAndSave(scoreId: String) async -> String? {
        await lastIO?.value
        guard clear(scoreId: scoreId) else { return nil }
        await lastIO?.value
        if retired { return nil }
        if let saveFailure { return saveFailure }
        guard book.canSave else {
            return error ?? String(localized: "The practice history could not be read.")
        }
        return nil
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
        case .failure(HistoryFileError.unprotected):
            needsSave = book.loadFailed(setAside: false)
            error = Self.unprotectedMessage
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
            guard let self, self.book.canSave, !self.retired else { return }
            let file = self.file
            let entries = self.book.entries
            let failure = await Task.detached(priority: .utility) { () -> Error? in
                do {
                    try file.save(entries)
                    return nil
                } catch {
                    return error
                }
            }.value
            self.saveFailure = failure?.localizedDescription
            switch failure {
            case nil:
                break
            case HistoryFileError.unprotected?:
                self.book.storageUnavailable()
                self.error = Self.unprotectedMessage
            case let failure?:
                self.error = String(localized: "Could not save the practice history: \(failure.localizedDescription)")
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

    private static let unprotectedMessage = String(
        localized:
            "The practice history could not be kept off device backups, so it is not saved. New sessions are shown but not saved."
    )

    /// The history stays on this device: not in iCloud or device backups. Throws unless the exclusion
    /// is in place afterwards.
    nonisolated static func excludeFromBackup(_ directory: URL) throws {
        var url = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
        url.removeAllCachedResourceValues()
        guard try url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true else {
            throw CocoaError(.fileWriteUnknown)
        }
    }
}
