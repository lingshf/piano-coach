import ScoreCore
import SwiftUI

/// The app's theme (Settings, Display): follow the system, or always light or dark. UI tests set it with the
/// launch argument `-appearance light|dark`.
enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark

    static let key = "appearance"

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// `nil` follows the system.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// The score zoom a profile's practice screen opens with (Settings, Display). The practice screen also
/// remembers the last zoom used, under the same per-profile key (`ScoreZoomPreference`).
struct DefaultZoomPicker: View {
    let profileId: String
    @State private var zoom = ScoreZoom.standard

    var body: some View {
        Picker(selection: $zoom) {
            // A pinch can leave the zoom between steps; it stays selectable.
            ForEach(Set(ScoreZoom.steps + [zoom]).sorted(), id: \.self) { step in
                Text("\(step)%").tag(step)
            }
        } label: {
            Label("Score zoom", systemImage: "plus.magnifyingglass")
        }
        .accessibilityIdentifier("settingsZoom")
        .onAppear { zoom = ScoreZoomPreference.zoom(for: profileId) }
        .onChange(of: zoom) { _, value in
            ScoreZoomPreference.remember(value, for: profileId)
        }
    }
}
