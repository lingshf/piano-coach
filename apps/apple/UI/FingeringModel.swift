import Foundation
import Observation
import ScoreCore

/// Finger numbers on the score (A25): which are shown (Off, Key notes or All) and the player's own marks on each
/// piece, saved in `marks.json` across restarts. Marks belong to the piece, not to a profile. Guidance only, never
/// graded.
@MainActor
@Observable
final class FingeringModel {
    static let modeKey = "fingering.display"
    /// The former on/off switch, read once to migrate it: on becomes Key notes, off stays Off.
    static let legacyShowKey = "fingering.show"

    /// Key notes by default; chosen in Settings › Display and the practice ⋯ menu.
    var mode: FingeringDisplayMode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: Self.modeKey) }
    }

    /// Whether any finger numbers are shown.
    var show: Bool { mode != .off }
    private(set) var marks = FingerMarks()
    /// Why the marks could not be read or saved, until dismissed.
    var warning: String?
    /// The saved file could not be read or moved aside: nothing is written over it.
    private var readOnly = false
    @ObservationIgnored private let file: FingerMarksFile

    init(file: FingerMarksFile = FingerMarksFile(url: FingeringModel.defaultURL)) {
        self.file = file
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: "uiTestFreshData") {
            defaults.removeObject(forKey: Self.modeKey)
            defaults.removeObject(forKey: Self.legacyShowKey)
        }
        mode = FingeringDisplayMode.saved(
            defaults.string(forKey: Self.modeKey), legacyShow: defaults.object(forKey: Self.legacyShowKey) as? Bool)
        if defaults.object(forKey: Self.legacyShowKey) != nil {
            defaults.set(mode.rawValue, forKey: Self.modeKey)
            defaults.removeObject(forKey: Self.legacyShowKey)
        }
        do {
            marks = try file.load()
        } catch FingerMarksError.setAside(let aside) {
            warning = String(localized: "Your finger numbers could not be read. The file was kept as \(aside).")
        } catch {
            readOnly = true
            warning = String(localized: "Your finger numbers could not be read; new ones won't be saved.")
        }
    }

    /// `Application Support/Fingering/marks.json`. UI tests keep it in a temporary directory: one named by
    /// `-uiTestFingeringDir` (kept across relaunches), else a new one with `-uiTestFreshData YES`.
    static var defaultURL: URL {
        let defaults = UserDefaults.standard
        let directory: URL
        if let name = defaults.string(forKey: "uiTestFingeringDir"), !name.isEmpty {
            directory = FileManager.default.temporaryDirectory.appending(path: name)
        } else if defaults.bool(forKey: "uiTestFreshData") {
            directory = FileManager.default.temporaryDirectory.appending(path: "uitest-\(UUID().uuidString)")
        } else {
            directory = URL.applicationSupportDirectory.appending(path: "Fingering")
        }
        return directory.appending(path: "marks.json")
    }

    func display(for piece: String) -> FingerDisplay {
        FingerDisplay(mode: mode, marks: marks.marks(for: piece))
    }

    /// Sets finger 1–5 (0: no finger) on a note, or back to the default with `nil`, and saves.
    func set(_ finger: Int?, piece: String, note: FingeredNote) {
        marks.set(finger, piece: piece, index: note.index, pitch: note.pitch)
        guard !readOnly else { return }
        do {
            try file.save(marks)
        } catch {
            warning = String(localized: "Your finger numbers could not be saved: \(error.localizedDescription)")
        }
    }
}
