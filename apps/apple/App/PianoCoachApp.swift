import CoreMIDI
import Observation
import Practice
import ScoreCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

@main
struct PianoCoachApp: App {
    @State private var midi = MIDIManager()
    @State private var settings = AppSettings()
    @State private var fakePiano = FakePiano()
    @State private var profiles = ProfileModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(midi)
                .environment(settings)
                .environment(fakePiano)
                .environment(profiles)
                .task(id: settings.fakePianoEnabled) {
                    fakePiano.onTopologyChange = midi.refresh
                    midi.outputRefusal = { [fakePiano] id in fakePiano.refusal(for: id) }
                    if settings.fakePianoEnabled { fakePiano.plugIn() } else { fakePiano.unplug() }
                }
                // All notes off to the connected piano when the app leaves, demo or not (R7).
                .onChange(of: scenePhase) { _, phase in
                    if phase == .background { midi.cleanUpConnectedPiano() }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.willTerminateNotification)) { _ in
                    midi.cleanUpConnectedPiano()
                }
        }
    }
}

/// Small user preferences.
@MainActor
@Observable
final class AppSettings {

    /// Shows the simulated test piano (`FakePiano`); also set by the launch argument `-fakePiano YES`.
    var fakePianoEnabled: Bool {
        didSet { UserDefaults.standard.set(fakePianoEnabled, forKey: FakePiano.enabledKey) }
    }

    init() {
        fakePianoEnabled = UserDefaults.standard.bool(forKey: FakePiano.enabledKey)
        // The demo output is no longer chosen by hand; it follows the connected piano.
        UserDefaults.standard.removeObject(forKey: "demo.destination")
    }
}

/// Opens the profile picker or the score library, with the current profile's history.
struct RootView: View {
    @Environment(ProfileModel.self) private var profiles

    var body: some View {
        @Bindable var profiles = profiles
        Group {
            if let current = profiles.current, let history = profiles.history, !profiles.choosing {
                LibraryView(profile: current)
                    .environment(history)
                    .id(current.id)
            } else if profiles.loaded {
                ProfilePickerView()
            } else {
                ProgressView()
            }
        }
        .tint(Style.accent)
        .sheet(isPresented: $profiles.showProfiles) {
            ProfilesView()
        }
        .alert(
            "Profiles",
            isPresented: Binding(get: { profiles.error != nil }, set: { if !$0 { profiles.error = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(profiles.error ?? "")
        }
    }
}

/// The score list beside the score on iPad; a navigation stack on iPhone.
struct LibraryView: View {
    let profile: Profile
    @Environment(MIDIManager.self) private var midi
    @Environment(ProfileModel.self) private var profiles
    @Environment(HistoryModel.self) private var history
    @State private var library = ScoreLibrary()
    @State private var selection: ScoreFile?
    @State private var showDevices = false
    @State private var showImporter = false
    @State private var importError: String?
    @State private var importing = false
    @State private var choosePrivateFolder = false
    @State private var filter = LibraryFilter()
    /// The list shows while no piece is chosen, also in iPad portrait, where it would start hidden; a chosen
    /// piece gets the whole width (the sidebar button brings the list back).
    @State private var columns = NavigationSplitViewVisibility.all

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            List(selection: $selection) {
                Section {
                    LibraryFilterBar(filter: $filter, catalog: LibraryText.catalog)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                let results = results
                if results.isEmpty {
                    Section {
                        Text("No pieces match. Try fewer filters or another search.")
                            .foregroundStyle(.secondary)
                    }
                } else if filter.sort == .level {
                    ForEach(LibraryCatalog.shelves(results) { $0.piece?.level }, id: \.level) { shelf in
                        Section(LibraryText.shelf(shelf.level)) {
                            rows(shelf.items)
                        }
                    }
                } else {
                    Section {
                        rows(results)
                    }
                }
                Section {
                    if importing {
                        ProgressView("Importing…")
                    } else {
                        Button {
                            showImporter = true
                        } label: {
                            Label("Import from Files…", systemImage: "square.and.arrow.down")
                        }
                    }
                } header: {
                    Text("My scores")
                } footer: {
                    Text("MusicXML (.musicxml, .xml) or .mxl. Copies stay on this device only.")
                }
                privateScoresSection
            }
            .navigationTitle("Piano Coach")
            .searchable(
                text: $filter.query, placement: .navigationBarDrawer(displayMode: .always),
                prompt: Text("Title, composer or pinyin")
            )
            .modifier(
                ScoreImportFlow(
                    isPresented: $showImporter, busy: $importing, library: library, testHook: true,
                    onImported: { selection = $0 }, onError: { importError = $0 })
            )
            .alert(
                "Import failed",
                isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(importError ?? "")
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        profiles.choosing = true
                    } label: {
                        Label {
                            Text("Switch profile")
                        } icon: {
                            Text(profile.picture)
                        }
                    }
                    .accessibilityIdentifier("switchProfile")
                }
                ToolbarItem(placement: .primaryAction) {
                    connectionButton
                }
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink {
                        HistoryView()
                    } label: {
                        Label("History", systemImage: "clock.arrow.circlepath")
                    }
                }
                ToolbarItem(placement: .secondaryAction) {
                    Button("Profiles", systemImage: "person.2") { profiles.showProfiles = true }
                        .accessibilityIdentifier("manageProfiles")
                }
                ToolbarItem(placement: .secondaryAction) {
                    NavigationLink {
                        AboutView(privatePieces: library.privatePieces)
                    } label: {
                        Label("About", systemImage: "info.circle")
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
        .onChange(of: selection) { _, chosen in
            columns = chosen == nil ? .all : .detailOnly
        }
    }

    /// The lingshf/scores checkout (docs/ux.md Library): chosen once in Files, then read in place.
    private var privateScoresSection: some View {
        Section {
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

    /// Built-in, private and imported pieces that pass the filter; an import without a level is "未分级 Unrated".
    private var results: [ScoreFile] {
        let last = Dictionary(history.entries.map { ($0.scoreId, $0.finishedAtMs) }, uniquingKeysWith: max)
        return LibraryText.catalog.select(
            library.bundled + library.privatePieces + library.imported, filter: filter, piece: \.piece, title: \.title,
            lastPractisedMs: { last[$0.id] })
    }

    private func rows(_ files: [ScoreFile]) -> some View {
        ForEach(files) { score in
            NavigationLink(value: score) {
                LibraryRow(file: score, best: Stars.best(in: history.entries, scoreId: score.id))
            }
            .swipeActions {
                if score.isImported {
                    Button("Delete", systemImage: "trash", role: .destructive) { deleteImported([score]) }
                }
            }
        }
    }

    private func deleteImported(_ files: [ScoreFile]) {
        if let selection, files.contains(selection) {
            self.selection = nil
        }
        Task {
            for file in files {
                do {
                    try await library.delete(file)
                    let failures = await profiles.clearEverywhere(scoreId: file.id)
                    if !failures.isEmpty {
                        importError = ProfileModel.clearFailed(failures)
                    }
                } catch {
                    importError = error.localizedDescription
                }
            }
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
