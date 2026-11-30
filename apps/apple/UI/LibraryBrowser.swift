import Practice
import ScoreCore
import SwiftUI

/// Library texts in the app's language, with the other language beside it (docs/ux.md "Library").
enum LibraryText {
    static let unrated = "未分级 Unrated"

    static var catalog: LibraryCatalog {
        ScoreFile.catalog ?? LibraryCatalog(levels: [], facets: [], pieces: [])
    }

    /// "1 · Starter 启蒙", or "未分级 Unrated" for pieces without a level.
    static func shelf(_ level: Int?) -> String {
        guard let level else {
            return unrated
        }
        guard let name = catalog.level(level)?.name else {
            return "\(level)"
        }
        let chinese = ScoreFile.chinese
        return "\(level) · \(name.inLanguage(chinese: chinese)) \(name.other(chinese: chinese))"
    }

    static func label(_ text: Bilingual) -> String { text.inLanguage(chinese: ScoreFile.chinese) }

    /// The composer, large language first: "Beethoven 贝多芬" (once if both are the same; nil if none).
    static func composer(_ file: ScoreFile) -> String? {
        guard let composer = file.piece?.composer, !label(composer).isEmpty else {
            return nil
        }
        let other = composer.other(chinese: ScoreFile.chinese)
        return other.isEmpty || other == label(composer) ? label(composer) : "\(label(composer)) \(other)"
    }
}

/// The level as a small coloured disc, "–" for an unrated piece.
struct LevelBadge: View {
    let level: Int?
    var size: CGFloat = 30

    var body: some View {
        Text(level.map(String.init) ?? "–")
            .font(.system(size: size * 0.5, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Self.colour(level).gradient, in: Circle())
            .accessibilityLabel(level.map { "Level \($0)" } ?? LibraryText.unrated)
    }

    static func colour(_ level: Int?) -> Color {
        switch level {
        case 1: .green
        case 2: .teal
        case 3: .blue
        case 4: .indigo
        case 5: .purple
        case 6: .pink
        default: .gray
        }
    }
}

/// An adult library row: level badge, both titles, composer, key · metre · length and the best stars.
struct LibraryRow: View {
    let file: ScoreFile
    let best: Int

    var body: some View {
        HStack(spacing: 12) {
            LevelBadge(level: file.piece?.level)
            VStack(alignment: .leading, spacing: 2) {
                Text(file.title).font(.body.weight(.semibold))
                if let other = file.otherTitle {
                    Text(other).font(.subheadline).foregroundStyle(.secondary)
                }
                let details = [LibraryText.composer(file), file.details.isEmpty ? nil : file.details]
                    .compactMap { $0 }
                if !details.isEmpty {
                    Text(details.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if file.isPrivate {
                Image(systemName: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(Text("Private"))
                    .accessibilityIdentifier("privatePiece")
            }
            if best > 0 {
                StarsView(count: best, size: 11)
            }
        }
        .padding(.vertical, 2)
    }
}

/// Adult filters: a level picker, a chip per tag facet and for length (several values each), the sort and
/// a clear button.
struct LibraryFilterBar: View {
    @Binding var filter: LibraryFilter
    let catalog: LibraryCatalog

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                levelMenu
                ForEach(catalog.facets, id: \.id) { facet in
                    let chosen = facet.values.filter { filter.tags.contains($0.id) }
                    Menu {
                        ForEach(facet.values, id: \.id) { value in
                            Toggle(LibraryText.label(value.label), isOn: tag(value.id))
                        }
                    } label: {
                        chip(LibraryText.label(facet.label), chosen.map { LibraryText.label($0.label) })
                    }
                    .menuActionDismissBehavior(.disabled)
                    .accessibilityIdentifier("facet-\(facet.id)")
                }
                Menu {
                    ForEach(PieceLength.allCases, id: \.self) { length in
                        Toggle(LibraryText.label(length.label), isOn: lengthBinding(length))
                    }
                } label: {
                    chip(
                        String(localized: "Length"),
                        PieceLength.allCases.filter { filter.lengths.contains($0) }.map { LibraryText.label($0.label) })
                }
                .menuActionDismissBehavior(.disabled)
                Menu {
                    Picker("Sort", selection: $filter.sort) {
                        Text("Level").tag(LibrarySort.level)
                        Text("Title").tag(LibrarySort.title)
                        Text("Recently practised").tag(LibrarySort.recent)
                    }
                } label: {
                    chip(String(localized: "Sort"), [], systemImage: "arrow.up.arrow.down")
                }
                .accessibilityIdentifier("librarySort")
                if filter.level != nil || filter.unrated || !filter.tags.isEmpty || !filter.lengths.isEmpty {
                    Button("Clear") {
                        filter = LibraryFilter(query: filter.query, sort: filter.sort)
                    }
                    .font(.subheadline.weight(.semibold))
                    .accessibilityIdentifier("clearFilters")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    private var levelMenu: some View {
        Menu {
            Picker("Level", selection: levelBinding) {
                Text("All levels").tag("all")
                ForEach(catalog.levels, id: \.level) { level in
                    Text(LibraryText.shelf(level.level)).tag("\(level.level)")
                }
                Text(LibraryText.unrated).tag("unrated")
            }
        } label: {
            let chosen = filter.unrated ? LibraryText.unrated : filter.level.map { LibraryText.shelf($0) }
            chip(String(localized: "Level"), chosen.map { [$0] } ?? [])
        }
        .accessibilityIdentifier("levelPicker")
    }

    private var levelBinding: Binding<String> {
        Binding {
            filter.unrated ? "unrated" : filter.level.map(String.init) ?? "all"
        } set: { value in
            filter.unrated = value == "unrated"
            filter.level = Int(value)
        }
    }

    private func tag(_ id: String) -> Binding<Bool> {
        Binding {
            filter.tags.contains(id)
        } set: { on in
            if on { filter.tags.insert(id) } else { filter.tags.remove(id) }
        }
    }

    private func lengthBinding(_ length: PieceLength) -> Binding<Bool> {
        Binding {
            filter.lengths.contains(length)
        } set: { on in
            if on { filter.lengths.insert(length) } else { filter.lengths.remove(length) }
        }
    }

    private func chip(_ title: String, _ chosen: [String], systemImage: String = "chevron.down") -> some View {
        let active = !chosen.isEmpty
        return HStack(spacing: 4) {
            Text(active ? chosen.joined(separator: ", ") : title).lineLimit(1)
            Image(systemName: systemImage).font(.caption2.weight(.bold))
        }
        .font(.subheadline.weight(.medium))
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .foregroundStyle(active ? Color.white : Color.primary)
        .background(active ? AnyShapeStyle(Style.accent) : AnyShapeStyle(.quaternary), in: Capsule())
        .frame(maxWidth: 260)
    }
}
