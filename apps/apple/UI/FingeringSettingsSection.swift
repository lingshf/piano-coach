import SwiftUI

/// Settings › Display: finger numbers on the score (A25).
struct FingeringSettingsSection: View {
    @Environment(FingeringModel.self) private var fingering

    var body: some View {
        @Bindable var fingering = fingering
        SwiftUI.Section {
            Toggle(isOn: $fingering.show) {
                Label("Finger numbers", systemImage: "hand.raised")
            }
            .accessibilityIdentifier("settingsFingering")
        } header: {
            Text("Display")
        } footer: {
            Text("Suggested fingers are drawn lighter. Tap a note on the score to set your own; they are never graded.")
        }
    }
}
