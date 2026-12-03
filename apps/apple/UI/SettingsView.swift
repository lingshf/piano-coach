import Practice
import SwiftUI
import UniformTypeIdentifiers

/// Settings (docs/ux.md Navigation, at the bottom of the sidebar): the piano, profiles, private scores and About.
struct SettingsView: View {
    @Environment(MIDIManager.self) private var midi
    @Environment(ProfileModel.self) private var profiles
    @Environment(ScoreLibrary.self) private var library
    @Environment(AppNavigation.self) private var navigation
    @State private var choosePrivateFolder = false

    var body: some View {
        Form {
            SwiftUI.Section("Piano") {
                Button {
                    navigation.showDevices = true
                } label: {
                    LabeledContent {
                        Text(PianoStatus(midi.connection).title)
                    } label: {
                        Label("Piano", systemImage: "pianokeys")
                    }
                }
                .accessibilityIdentifier("settingsPiano")
            }
            SwiftUI.Section("Profiles") {
                Button("Switch profile", systemImage: "person.crop.circle") {
                    profiles.choosing = true
                }
                .accessibilityIdentifier("settingsSwitchProfile")
                Button("Profiles", systemImage: "person.2") {
                    profiles.showProfiles = true
                }
                .accessibilityIdentifier("manageProfiles")
            }
            privateScoresSection
            FingeringSettingsSection()
            SwiftUI.Section {
                NavigationLink {
                    AboutView(privatePieces: library.privatePieces)
                } label: {
                    Label("About", systemImage: "info.circle")
                }
                .accessibilityIdentifier("settingsAbout")
            }
        }
        .navigationTitle("Settings")
        .modifier(TopLevelToolbar())
    }

    /// The lingshf/scores checkout (docs/ux.md Library): chosen once in Files, then read in place.
    private var privateScoresSection: some View {
        SwiftUI.Section {
            if let folder = library.privateFolder {
                LabeledContent {
                    Text("\(library.privatePieces.count) pieces")
                } label: {
                    Label(folder, systemImage: "folder")
                }
                .accessibilityIdentifier("privateScoresFolder")
                if let error = library.privateError {
                    Text(error).foregroundStyle(Style.tryAgain)
                        .accessibilityIdentifier("privateScoresError")
                }
                Button("Stop using this folder", systemImage: "folder.badge.minus", role: .destructive) {
                    library.forgetPrivateFolder()
                }
            } else {
                Button("Choose private scores folder…", systemImage: "folder.badge.plus") {
                    choosePrivateFolder = true
                }
                .accessibilityIdentifier("choosePrivateScores")
            }
        } header: {
            Text("Private scores")
        } footer: {
            Text(
                "A local checkout of your lingshf/scores repo, for example in Files or iCloud Drive. Its pieces are read from that folder and never copied."
            )
        }
        .fileImporter(isPresented: $choosePrivateFolder, allowedContentTypes: [.folder]) { result in
            if case .success(let folder) = result {
                Task { await library.choosePrivateFolder(folder) }
            }
        }
    }
}
