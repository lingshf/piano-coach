import Foundation
import Observation
import Practice

/// Each profile's practice settings for each piece (docs/ux.md "Practice settings", A32): the piece detail's
/// settings card writes them and the practice screen starts its sessions from them. They are saved in the
/// profile's `settings-<id>.json` (`PracticeSettingsFile`, beside its history and like it kept off device backups),
/// so a piece opens with its settings after a restart too (R10.8, R14.7). A profile's file is read when the
/// profile is chosen; writes run off the main actor, one at a time in order.
@MainActor
@Observable
final class PracticeSettingsStore {
    private struct Key: Hashable {
        let profileId: String
        let scoreId: String
    }

    /// Shown once, e.g. when the saved settings could not be read or saved.
    var error: String?

    private var settings: [Key: PracticeSettings] = [:]
    /// The profiles whose file has been read, and those whose file must not be written over (it could not be read
    /// or set aside).
    @ObservationIgnored private var loaded: Set<String> = []
    @ObservationIgnored private var readOnly: Set<String> = []
    @ObservationIgnored private var forgotten: Set<String> = []
    @ObservationIgnored private let file: (String) -> PracticeSettingsFile
    @ObservationIgnored private var lastWrite: Task<Void, Never>?

    init(file: @escaping (String) -> PracticeSettingsFile) {
        self.file = file
    }

    /// The settings for this profile and piece, or the defaults.
    func settings(profileId: String?, scoreId: String) -> PracticeSettings {
        guard let profileId else { return PracticeSettings() }
        return settings[Key(profileId: profileId, scoreId: scoreId)] ?? PracticeSettings()
    }

    func set(_ value: PracticeSettings, profileId: String?, scoreId: String) {
        guard let profileId, !forgotten.contains(profileId) else { return }
        load(profileId)
        let key = Key(profileId: profileId, scoreId: scoreId)
        guard settings[key] != value else { return }
        settings[key] = value
        save(profileId)
    }

    /// A deleted profile: its settings are dropped and its file is no longer written, once pending writes finish.
    func forget(profileId: String) async {
        forgotten.insert(profileId)
        settings = settings.filter { $0.key.profileId != profileId }
        await lastWrite?.value
    }

    /// Reads the profile's saved settings, once; `ProfileModel` calls it when the profile is chosen, so views
    /// never read the file.
    func load(_ profileId: String) {
        guard !loaded.contains(profileId) else { return }
        loaded.insert(profileId)
        do {
            for (scoreId, value) in try file(profileId).load() {
                settings[Key(profileId: profileId, scoreId: scoreId)] = value
            }
        } catch HistoryFileError.setAside(let keptAs) {
            error = String(
                localized: "Your practice settings could not be read. They were kept as \(keptAs) and start again.")
        } catch {
            readOnly.insert(profileId)
            self.error = String(localized: "Your practice settings could not be read; changes won't be saved.")
        }
    }

    private func save(_ profileId: String) {
        guard !readOnly.contains(profileId) else { return }
        let file = file(profileId)
        let pieces = Dictionary(
            uniqueKeysWithValues: settings.filter { $0.key.profileId == profileId }.map { ($0.key.scoreId, $0.value) })
        let previous = lastWrite
        lastWrite = Task { [weak self] in
            await previous?.value
            guard let self, !self.forgotten.contains(profileId) else { return }
            let failure = await Task.detached(priority: .utility) { () -> Error? in
                do {
                    try file.save(pieces)
                    return nil
                } catch {
                    return error
                }
            }.value
            if let failure {
                self.error = String(
                    localized: "Could not save your practice settings: \(failure.localizedDescription)")
            }
        }
    }
}
