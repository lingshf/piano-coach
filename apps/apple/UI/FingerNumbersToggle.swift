import SwiftUI

/// Settings › Display row: finger numbers on the score (A25).
struct FingerNumbersToggle: View {
    @Environment(FingeringModel.self) private var fingering

    var body: some View {
        @Bindable var fingering = fingering
        Toggle(isOn: $fingering.show) {
            Label("Finger numbers", systemImage: "hand.raised")
        }
        .accessibilityIdentifier("settingsFingering")
    }
}
