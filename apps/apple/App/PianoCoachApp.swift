import CoreMIDI
import Observation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

@main
struct PianoCoachApp: App {
    @State private var midi = MIDIManager()
    @State private var settings = AppSettings()
    @State private var fakePiano = FakePiano()
    @State private var history = HistoryModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(midi)
                .environment(settings)
                .environment(fakePiano)
                .environment(history)
                .task(id: settings.fakePianoEnabled) {
                    fakePiano.onTopologyChange = midi.refresh
                    if settings.fakePianoEnabled { fakePiano.plugIn() } else { fakePiano.unplug() }
                }
                // All notes off to the connected piano when the app leaves, demo or not (R7).
                .onChange(of: scenePhase) { _, phase in
                    if phase == .background { midi.releaseConnectedPiano() }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.willTerminateNotification)) { _ in
                    midi.releaseConnectedPiano()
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

/// Score list beside the score on iPad; a navigation stack on iPhone.
struct RootView: View {
    @Environment(MIDIManager.self) private var midi
    @Environment(HistoryModel.self) private var history
    @State private var library = ScoreLibrary()
    @State private var selection: ScoreFile?
    @State private var showDevices = false
    @State private var showImporter = false
    @State private var importError: String?
    @State private var importing = false

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section("Built-in") {
                    ForEach(library.bundled) { score in
                        NavigationLink(value: score) {
                            Label(score.title, systemImage: "music.note")
                        }
                    }
                }
                Section {
                    ForEach(library.imported) { score in
                        NavigationLink(value: score) {
                            Label(score.title, systemImage: "doc.richtext")
                        }
                    }
                    .onDelete(perform: deleteImported)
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
            }
            .navigationTitle("Piano Coach")
            .fileImporter(
                isPresented: $showImporter, allowedContentTypes: Self.importTypes, allowsMultipleSelection: true,
                onCompletion: importFiles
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
                    NavigationLink {
                        AboutView()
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
    }

    /// MusicXML has no system type, so any file can be picked; `ScoreImport` checks the content.
    private static let importTypes: [UTType] =
        [UTType(filenameExtension: "musicxml"), UTType(filenameExtension: "mxl"), .xml, .zip, .data]
        .compactMap { $0 }

    private func importFiles(_ result: Result<[URL], Error>) {
        let urls: [URL]
        do {
            urls = try result.get()
        } catch {
            importError = error.localizedDescription
            return
        }
        importing = true
        Task {
            var failures: [String] = []
            var last: ScoreFile?
            for url in urls {
                do {
                    last = try await library.importFile(at: url)
                } catch {
                    failures.append("\(url.lastPathComponent): \(error.localizedDescription)")
                }
            }
            importing = false
            if let last {
                selection = last
            }
            if !failures.isEmpty {
                importError = failures.joined(separator: "\n")
            }
        }
    }

    private func deleteImported(at offsets: IndexSet) {
        let files = offsets.map { library.imported[$0] }
        if let selection, files.contains(selection) {
            self.selection = nil
        }
        Task {
            for file in files {
                do {
                    try await library.delete(file)
                    history.clear(scoreId: file.id)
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
