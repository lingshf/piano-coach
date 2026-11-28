import CoreMIDI
import Observation
import SwiftUI
import UniformTypeIdentifiers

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
