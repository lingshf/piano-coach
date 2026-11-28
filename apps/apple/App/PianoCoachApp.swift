import CoreMIDI
import Observation
import SwiftUI

@main
struct PianoCoachApp: App {
    @State private var midi = MIDIManager()
    @State private var settings = AppSettings()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(midi)
                .environment(settings)
        }
    }
}

/// Small user preferences.
@MainActor
@Observable
final class AppSettings {
    /// `nil` plays the demo through the device speaker.
    var demoDestination: MIDIUniqueID? {
        didSet {
            if let demoDestination {
                UserDefaults.standard.set(Int(demoDestination), forKey: "demo.destination")
            } else {
                UserDefaults.standard.removeObject(forKey: "demo.destination")
            }
        }
    }

    init() {
        demoDestination = (UserDefaults.standard.object(forKey: "demo.destination") as? Int).map { MIDIUniqueID($0) }
    }
}

/// Score list beside the score on iPad; a navigation stack on iPhone.
struct RootView: View {
    @Environment(MIDIManager.self) private var midi
    @State private var scores = ScoreFile.bundled()
    @State private var selection: ScoreFile?
    @State private var showDevices = false

    var body: some View {
        NavigationSplitView {
            List(scores, selection: $selection) { score in
                NavigationLink(value: score) {
                    Label(score.title, systemImage: "music.note")
                }
            }
            .navigationTitle("Piano Coach")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    connectionButton
                }
                ToolbarItem(placement: .secondaryAction) {
                    NavigationLink {
                        LicensesView()
                    } label: {
                        Label("Licenses", systemImage: "doc.text")
                    }
                }
            }
        } detail: {
            if let selection {
                ScoreScreen(file: selection, showDevices: $showDevices)
                    .id(selection.id)
            } else {
                ContentUnavailableView("Choose a piece", systemImage: "music.note.list")
            }
        }
        .sheet(isPresented: $showDevices) {
            DevicesView()
        }
    }

    private var connectionButton: some View {
        Button {
            showDevices = true
        } label: {
            switch midi.connection {
            case .connected(let device):
                Label(device.name, systemImage: "pianokeys.inverse")
            case .lost:
                Label("Piano disconnected", systemImage: "exclamationmark.triangle")
            case .none:
                Label("Connect piano", systemImage: "pianokeys")
            }
        }
    }
}
