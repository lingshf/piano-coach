import Practice
import SwiftUI
import UniformTypeIdentifiers

/// Settings (docs/ux.md Navigation, at the bottom of the sidebar): the piano, profiles, score tools, display and
/// About.
struct SettingsView: View {
    @Environment(MIDIManager.self) private var midi
    @Environment(ProfileModel.self) private var profiles
    @Environment(ScoreLibrary.self) private var library
    @Environment(AppNavigation.self) private var navigation
    @AppStorage(Appearance.key) private var appearance = Appearance.system
    @State private var choosePrivateFolder = false
    @State private var showImporter = false
    @State private var importing = false
    @State private var importError: String?

    var body: some View {
        Form {
            pianoSection
            profilesSection
            scoreToolsSection
            privateScoresSection
            displaySection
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
        .modifier(
            ScoreImportFlow(
                isPresented: $showImporter, busy: $importing, library: library,
                onImported: { navigation.open($0) }, onError: { importError = $0 })
        )
        .alert(
            "Import failed",
            isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importError ?? "")
        }
    }

    // MARK: - Piano

    /// Where notes come from, where the app sends to the piano and where the demo plays. Each opens the piano
    /// connection sheet; the outputs follow the connected piano (`DemoRoute`).
    private var pianoSection: some View {
        SwiftUI.Section {
            pianoRow("Input", systemImage: "pianokeys", value: PianoStatus(midi.connection).title)
                .accessibilityIdentifier("settingsPiano")
            pianoRow(
                "Output", systemImage: "cable.connector",
                value: midi.demoDestination?.name ?? String(localized: "None")
            )
            .accessibilityIdentifier("settingsPianoOutput")
            pianoRow(
                "Demo output", systemImage: "speaker.wave.2",
                value: midi.demoPiano?.name ?? String(localized: "This device")
            )
            .accessibilityIdentifier("settingsDemoOutput")
        } header: {
            Text("Piano")
        } footer: {
            Text("The demo plays on the connected piano, or on this device when none is connected.")
        }
    }

    private func pianoRow(_ title: LocalizedStringKey, systemImage: String, value: String) -> some View {
        Button {
            navigation.showDevices = true
        } label: {
            LabeledContent {
                Text(value)
            } label: {
                Label(title, systemImage: systemImage)
            }
            .contentShape(Rectangle())
        }
        .foregroundStyle(.primary)
    }

    // MARK: - Profiles

    /// Add, rename and delete profiles (docs/ux.md Profiles); deleting asks again and names what goes.
    private var profilesSection: some View {
        SwiftUI.Section {
            ForEach(profiles.profiles) { profile in
                Button {
                    profiles.editing = .existing(profile)
                } label: {
                    HStack(spacing: 12) {
                        InitialsAvatar(nickname: profile.nickname, size: 32)
                        Text(profile.nickname).foregroundStyle(.primary)
                        Spacer()
                        if profile.id == profiles.current?.id {
                            Text("Current").foregroundStyle(.secondary)
                        }
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityHint(Text("Rename or delete"))
                .accessibilityIdentifier("editProfile-\(profile.nickname)")
            }
            Button("Add profile", systemImage: "person.badge.plus") { profiles.editing = .new }
                .disabled(profiles.profiles.count >= Profiles.maxProfiles)
                .accessibilityIdentifier("addProfile")
            Button("Switch profile", systemImage: "person.crop.circle") {
                profiles.choosing = true
            }
            .disabled(profiles.profiles.count < 2)
            .accessibilityIdentifier("settingsSwitchProfile")
        } header: {
            Text("Profiles")
        } footer: {
            if profiles.profiles.count >= Profiles.maxProfiles {
                Text("This device has \(Profiles.maxProfiles) profiles, the most it keeps.")
            } else {
                Text("Up to \(Profiles.maxProfiles) profiles. Each has its own history, stars and daily goal.")
            }
        }
    }

    // MARK: - Score tools

    private var scoreToolsSection: some View {
        SwiftUI.Section {
            if importing {
                ProgressView("Importing…")
            } else {
                Button("Import from Files…", systemImage: "square.and.arrow.down") {
                    showImporter = true
                }
                .accessibilityIdentifier("settingsImport")
            }
        } header: {
            Text("Score tools")
        } footer: {
            Text("MusicXML (.musicxml, .xml) or .mxl. Copies stay on this device only.")
        }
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

    // MARK: - Display

    private var displaySection: some View {
        SwiftUI.Section {
            Picker(selection: $appearance) {
                ForEach(Appearance.allCases) { option in
                    Text(option.title).tag(option)
                }
            } label: {
                Label("Theme", systemImage: "circle.lefthalf.filled")
            }
            .accessibilityIdentifier("settingsTheme")
            if let profile = profiles.current {
                DefaultZoomPicker(profileId: profile.id)
                    .id(profile.id)
            }
            FingerNumbersToggle()
        } header: {
            Text("Display")
        } footer: {
            Text(
                "The score zoom is kept for each profile; the practice screen starts with it. "
                    + "Key notes suggests fingers only at a phrase start, after a rest and where the hand moves; "
                    + "suggestions are drawn lighter. Tap a note on the score to set your own. "
                    + "Fingers are never graded."
            )
        }
    }
}
