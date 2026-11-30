import Practice
import ScoreCore
import SwiftUI

/// A piece before practising it (docs/ux.md Navigation): its titles, composer, level and details, the best
/// stars, a preview of the score, the attribution, the practice settings card, Start and Listen.
struct PieceDetailView: View {
    let file: ScoreFile

    @Environment(MIDIManager.self) private var midi
    @Environment(HistoryModel.self) private var history
    @Environment(ProfileModel.self) private var profiles
    @Environment(ScoreLibrary.self) private var library
    @Environment(PracticeSettingsStore.self) private var store
    @Environment(AppNavigation.self) private var navigation

    /// The score laid out once for the preview; it also gives the section editor its measures.
    @State private var preview: LoadedScore?
    @State private var previewError: String?
    @State private var confirmDelete = false
    @State private var deleteError: String?
    /// The piece was deleted, but clearing its history failed: going back once that is said.
    @State private var deleted = false

    /// The preview is laid out for a view this wide and scaled to the width it gets.
    private static let previewViewWidth = 560.0

    var body: some View {
        List {
            SwiftUI.Section {
                header
            }
            SwiftUI.Section {
                previewContent
                if let attribution = file.attribution {
                    Text(attribution)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("attribution")
                }
            }
            if case .none = midi.connection {
                SwiftUI.Section {
                    Text("No piano connected.")
                        .foregroundStyle(.secondary)
                    Button("Connect piano", systemImage: "pianokeys") {
                        navigation.showDevices = true
                    }
                    .frame(minHeight: 44)
                }
            }
            PracticeSettingsCard(settings: settings, score: preview)
        }
        .navigationTitle(file.title)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            actions
        }
        .modifier(TopLevelToolbar())
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if file.isImported {
                    moreMenu
                }
            }
        }
        .confirmationDialog(
            "Delete \(file.title)?", isPresented: $confirmDelete, titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive, action: delete)
        } message: {
            Text("The score and its practice history are removed from this device.")
        }
        .alert(
            "Delete failed",
            isPresented: Binding(get: { deleteError != nil }, set: { if !$0 { deleteError = nil } })
        ) {
            Button("OK", role: .cancel) {
                if deleted { navigation.path = [] }
            }
        } message: {
            Text(deleteError ?? "")
        }
        .task {
            await loadPreview()
        }
    }

    // MARK: - Content

    private var header: some View {
        let best = Stars.best(in: history.entries, scoreId: file.id)
        return HStack(alignment: .top, spacing: 14) {
            LevelBadge(level: file.piece?.level, size: 44)
            VStack(alignment: .leading, spacing: 4) {
                Text(file.title)
                    .font(.title2.weight(.semibold))
                if let other = file.otherTitle {
                    Text(other)
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
                if let composer = LibraryText.composer(file) {
                    Text(composer)
                        .font(.subheadline)
                }
                let facts = [LibraryText.shelf(file.piece?.level), file.details].filter { !$0.isEmpty }
                Text(facts.joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if best > 0 {
                    StarsView(count: best, size: 14)
                        .padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("detailHeader")
    }

    @ViewBuilder
    private var previewContent: some View {
        if let preview, !preview.pages.isEmpty {
            ScorePreview(score: preview, systems: 1)
                .padding(.vertical, 4)
        } else if preview != nil {
            Text("This score has no pages to show.")
                .foregroundStyle(.secondary)
        } else if let previewError {
            Label("This score can't be shown. \(previewError)", systemImage: "exclamationmark.triangle")
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("previewError")
        } else {
            HStack(spacing: 10) {
                ProgressView()
                Text("Loading the score…")
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 120)
        }
    }

    /// Listen and Start, always in reach at the bottom.
    private var actions: some View {
        HStack(spacing: 12) {
            Button {
                navigation.path.append(.practice(file, .listen))
            } label: {
                Label("Listen", systemImage: "speaker.wave.2")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("detailListen")
            Button {
                navigation.path.append(.practice(file, .start))
            } label: {
                Label("Start", systemImage: "play.fill")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("detailStart")
        }
        .disabled(previewError != nil)
        .font(.headline)
        .padding(.horizontal)
        .padding(.vertical, 8)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    /// The piece's own actions; only an imported piece has any (Delete).
    private var moreMenu: some View {
        Menu {
            Button("Delete", systemImage: "trash", role: .destructive) {
                confirmDelete = true
            }
            .accessibilityIdentifier("detailDelete")
        } label: {
            Label("More", systemImage: "ellipsis.circle")
                .frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityIdentifier("detailMenu")
    }

    // MARK: - Settings

    /// This profile's settings for this piece.
    private var settings: Binding<PracticeSettings> {
        let profileId = profiles.current?.id
        return Binding(
            get: { store.settings(profileId: profileId, scoreId: file.id) },
            set: { store.set($0, profileId: profileId, scoreId: file.id) }
        )
    }

    // MARK: - Actions

    private func loadPreview() async {
        guard preview == nil else { return }
        do {
            let width = ScoreZoom.layoutWidth(forViewWidth: Self.previewViewWidth, percent: ScoreZoom.standard)
            let loaded = try await ScoreEngine.shared.load(file, width: width)
            preview = loaded
            previewError = nil
            settings.wrappedValue = settings.wrappedValue.validated(measures: loaded.measureRange)
        } catch {
            previewError = error.localizedDescription
        }
    }

    private func delete() {
        Task {
            do {
                try await library.delete(file)
            } catch {
                deleteError = error.localizedDescription
                return
            }
            let failures = await profiles.clearEverywhere(scoreId: file.id)
            if failures.isEmpty {
                navigation.path = []
            } else {
                deleted = true
                deleteError = ProfileModel.clearFailed(failures)
            }
        }
    }
}
