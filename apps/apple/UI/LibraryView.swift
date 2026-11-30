import Practice
import ScoreCore
import SwiftUI

/// The Library destination: filters, search, the pieces by level and importing your own scores.
struct LibraryView: View {
    @Environment(ProfileModel.self) private var profiles
    @Environment(HistoryModel.self) private var history
    @Environment(ScoreLibrary.self) private var library
    @Environment(AppNavigation.self) private var navigation
    @State private var showImporter = false
    @State private var importError: String?
    @State private var importing = false
    @State private var filter = LibraryFilter()

    var body: some View {
        List {
            SwiftUI.Section {
                LibraryFilterBar(filter: $filter, catalog: LibraryText.catalog)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
            let results = results
            if results.isEmpty {
                SwiftUI.Section {
                    Text("No pieces match. Try fewer filters or another search.")
                        .foregroundStyle(.secondary)
                }
            } else if filter.sort == .level {
                ForEach(LibraryCatalog.shelves(results) { $0.piece?.level }, id: \.level) { shelf in
                    SwiftUI.Section(LibraryText.shelf(shelf.level)) {
                        rows(shelf.items)
                    }
                }
            } else {
                SwiftUI.Section {
                    rows(results)
                }
            }
            SwiftUI.Section {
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
        .navigationTitle("Library")
        .searchable(
            text: $filter.query, placement: .navigationBarDrawer(displayMode: .always),
            prompt: Text("Title, composer or pinyin")
        )
        .modifier(
            ScoreImportFlow(
                isPresented: $showImporter, busy: $importing, library: library, testHook: true,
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
        .modifier(TopLevelToolbar())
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
            NavigationLink(value: PieceRoute.detail(score)) {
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
        if navigation.path.contains(where: { files.contains($0.file) }) {
            navigation.path = []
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
}
