import ScoreCore
import SwiftUI

/// Settings › Display row and the practice ⋯ menu: which finger numbers the score shows (A25,
/// docs/fingering.md "Sources and display").
struct FingerNumbersToggle: View {
    /// `settingsFingering` in Settings (a menu), `fingeringToggle` in the ⋯ menu (segmented).
    var identifier = "settingsFingering"
    var segmented = false
    @Environment(FingeringModel.self) private var fingering

    var body: some View {
        @Bindable var fingering = fingering
        let picker = Picker(selection: $fingering.mode) {
            ForEach(FingeringDisplayMode.allCases, id: \.self) { mode in
                Text(mode.title).tag(mode)
            }
        } label: {
            Label("Finger numbers", systemImage: "hand.raised")
        }
        if segmented {
            picker.pickerStyle(.segmented).accessibilityIdentifier(identifier)
        } else {
            picker.accessibilityIdentifier(identifier)
        }
    }
}

extension FingeringDisplayMode {
    var title: String {
        switch self {
        case .off: String(localized: "Off")
        case .keyNotes: String(localized: "Key notes")
        case .all: String(localized: "All")
        }
    }
}
