import Foundation
import Observation
import ScoreCore

/// Finger numbers on the score (A25): whether they are shown and the player's own marks on each piece, saved
/// in `marks.json` across restarts. Marks belong to the piece, not to a profile. Guidance only, never graded.
@MainActor
@Observable
final class FingeringModel {
    static let showKey = "fingering.show"

    /// Shown by default; switched in Settings › Display and the practice ⋯ menu.
    var show: Bool {
        didSet { UserDefaults.standard.set(show, forKey: Self.showKey) }
    }
    private(set) var marks = FingerMarks()
    /// Why the marks could not be read or saved, until dismissed.
    var warning: String?
    /// The saved file could not be read or moved aside: nothing is written over it.
    private var readOnly = false
    @ObservationIgnored private let file: FingerMarksFile

    init(file: FingerMarksFile = FingerMarksFile(url: FingeringModel.defaultURL)) {
        self.file = file
        if UserDefaults.standard.bool(forKey: "uiTestFreshData") {
            UserDefaults.standard.removeObject(forKey: Self.showKey)
        }
        show = UserDefaults.standard.object(forKey: Self.showKey) as? Bool ?? true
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
        FingerDisplay(show: show, marks: marks.marks(for: piece))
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
