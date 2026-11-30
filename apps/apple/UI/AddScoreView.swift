import ScoreCore
import SwiftUI
import UniformTypeIdentifiers

/// "Add score" (docs/ux.md "Library"): after a file is picked and checked, both titles, the composer, the level
/// and tags, prefilled from the file, with its key, metre, tempo and length shown. Nothing is kept until "Add".
struct AddScoreView: View {
    let pending: PendingImport
    let add: (ScoreMeta) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var titleZh: String
    @State private var titleEn: String
    @State private var composerZh: String
    @State private var composerEn: String
    @State private var level = 0
    @State private var tags = ""
    @State private var saving = false
    @State private var error: String?

    init(pending: PendingImport, add: @escaping (ScoreMeta) async throws -> Void) {
        self.pending = pending
        self.add = add
        let stem = (pending.originalName as NSString).deletingPathExtension
        let title = ScoreMeta.prefill(pending.facts.title.isEmpty ? stem : pending.facts.title)
        let composer = ScoreMeta.prefill(pending.facts.composer)
        _titleZh = State(initialValue: title.zh)
        _titleEn = State(initialValue: title.en)
        _composerZh = State(initialValue: composer.zh)
        _composerEn = State(initialValue: composer.en)
    }

    private var meta: ScoreMeta {
        let trim = { (s: String) in s.trimmingCharacters(in: .whitespacesAndNewlines) }
        return ScoreMeta(
            title: Bilingual(zh: trim(titleZh), en: trim(titleEn)),
            composer: Bilingual(zh: trim(composerZh), en: trim(composerEn)), level: level == 0 ? nil : level,
            tags: ScoreMeta.parseTags(tags))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(pending.facts.summary)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("importFacts")
                } header: {
                    Text(pending.originalName)
                }
                Section("Title") {
                    TextField("中文标题 · Chinese title", text: $titleZh)
                        .accessibilityIdentifier("importTitleZh")
                    TextField("English title", text: $titleEn)
                        .accessibilityIdentifier("importTitleEn")
                }
                Section("Composer") {
                    TextField("Composer", text: $composerEn)
                        .accessibilityIdentifier("importComposerEn")
                    TextField("作曲 · Composer (Chinese)", text: $composerZh)
                        .accessibilityIdentifier("importComposerZh")
                }
                Section {
                    Picker("Level", selection: $level) {
                        Text(LibraryText.unrated).tag(0)
                        ForEach(1...6, id: \.self) { Text(LibraryText.shelf($0)).tag($0) }
                    }
                    .accessibilityIdentifier("importLevel")
                    TextField("Tags", text: $tags, prompt: Text("folk, hands-together"))
                        .textInputAutocapitalization(.never)
                        .accessibilityIdentifier("importTags")
                } footer: {
                    Text("Tags are separated by commas.")
                }
                if let error {
                    Section {
                        Text(error).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Add score")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(saving)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add to my scores") { save() }
                        .disabled(saving || (meta.title.zh.isEmpty && meta.title.en.isEmpty))
                        .accessibilityIdentifier("importAdd")
                }
            }
        }
    }

    private func save() {
        saving = true
        error = nil
        Task {
            do {
                try await add(meta)
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
            saving = false
        }
    }
}

/// Picking files and then "Add score" for each, one after another. Failures are reported through `onError`, one
/// per line. With `uiTestImport` set (UI tests) a bundled library score is offered as if it had been picked.
struct ScoreImportFlow: ViewModifier {
    @Binding var isPresented: Bool
    @Binding var busy: Bool
    let library: ScoreLibrary
    var testHook = false
    var onImported: (ScoreFile) -> Void = { _ in }
    let onError: (String) -> Void
    @State private var queue: [PendingImport] = []

    /// MusicXML has no system type, so any file can be picked; `ScoreImport` checks the content.
    static let types: [UTType] =
        [UTType(filenameExtension: "musicxml"), UTType(filenameExtension: "mxl"), .xml, .zip, .data]
        .compactMap { $0 }

    @MainActor private static var testImportDone = false

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: $isPresented, allowedContentTypes: Self.types, allowsMultipleSelection: true) {
                result in
                switch result {
                case .success(let urls): Task { await prepare(urls) }
                case .failure(let error): onError(error.localizedDescription)
                }
            }
            .sheet(
                item: Binding(
                    get: { queue.first },
                    set: { if $0 == nil, !queue.isEmpty { queue.removeFirst() } })
            ) { pending in
                AddScoreView(pending: pending) { meta in
                    onImported(try await library.add(pending, meta: meta))
                }
            }
            .task {
                guard testHook, !Self.testImportDone,
                    let name = UserDefaults.standard.string(forKey: "uiTestImport"),
                    let url = Bundle.main.url(
                        forResource: name, withExtension: "musicxml", subdirectory: "library/scores")
                else { return }
                Self.testImportDone = true
                await prepare([url])
            }
    }

    private func prepare(_ urls: [URL]) async {
        busy = true
        var failures: [String] = []
        for url in urls {
            do {
                queue.append(try await library.prepare(url))
            } catch {
                failures.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        busy = false
        if !failures.isEmpty {
            onError(failures.joined(separator: "\n"))
        }
    }
}
