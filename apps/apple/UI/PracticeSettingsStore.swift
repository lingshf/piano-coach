import Observation
import Practice

/// Each profile's practice settings for each piece (docs/ux.md "Practice settings"), kept for this run of the
/// app: the piece detail's settings card writes them and the practice screen starts its sessions from them.
/// They are not saved to disk; a new launch starts from the defaults.
@MainActor
@Observable
final class PracticeSettingsStore {
    private struct Key: Hashable {
        let profileId: String
        let scoreId: String
    }

    private var settings: [Key: PracticeSettings] = [:]

    /// The settings for this profile and piece, or the defaults.
    func settings(profileId: String?, scoreId: String) -> PracticeSettings {
        guard let profileId else { return PracticeSettings() }
        return settings[Key(profileId: profileId, scoreId: scoreId)] ?? PracticeSettings()
    }

    func set(_ value: PracticeSettings, profileId: String?, scoreId: String) {
        guard let profileId else { return }
        let key = Key(profileId: profileId, scoreId: scoreId)
        if settings[key] != value {
            settings[key] = value
        }
    }
}
