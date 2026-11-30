import Practice
import ScoreCore
import SwiftUI

/// A kid's home (docs/ux.md): a big Continue card, today's goal, this week's stickers and a shelf of pieces
/// per level with their best stars, opened at the highest level with a starred piece. Switching profile needs no gate; the parent area does.
struct KidHomeView: View {
    let profile: Profile
    @Environment(ProfileModel.self) private var profiles
    @Environment(HistoryModel.self) private var history
    @Environment(MIDIManager.self) private var midi
    @State private var library = ScoreLibrary()
    @State private var path: [ScoreFile] = []
    @State private var showDevices = false

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        if let last = lastPiece {
                            continueCard(last)
                        }
                        progress
                        ForEach(shelves, id: \.level) { shelf in
                            shelfView(shelf.level, shelf.items)
                        }
                    }
                    .padding(20)
                }
                .onAppear {
                    // The lowest level is already at the top, under Continue and today's goal.
                    let start = LibraryCatalog.startShelf(
                        levels: shelves.map(\.level),
                        starred: shelves.filter { shelf in
                            shelf.items.contains { Stars.best(in: history.entries, scoreId: $0.id) > 0 }
                        }
                        .map(\.level))
                    if let start, start != shelves.first?.level {
                        proxy.scrollTo(Self.shelfID(start), anchor: .top)
                    }
                }
            }
            .background(Style.screenBackground)
            .navigationTitle("Hi, \(profile.nickname)!")
            .navigationDestination(for: ScoreFile.self) { file in
                ScoreScreen(file: file, showDevices: $showDevices, kid: true)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        profiles.choosing = true
                    } label: {
                        Label {
                            Text("Switch")
                        } icon: {
                            Text(profile.picture)
                        }
                        .labelStyle(.titleAndIcon)
                    }
                    .accessibilityIdentifier("switchProfile")
                }
                ToolbarItem(placement: .primaryAction) {
                    pianoButton
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Parent area", systemImage: "lock") { profiles.showParentArea = true }
                        .accessibilityIdentifier("parentArea")
                }
            }
        }
        // Connecting a piano is device setup, which is in the parent area (docs/ux.md).
        .sheet(isPresented: $showDevices, onDismiss: profiles.closeGate) {
            ParentGated { DevicesView() }
        }
        .task { await library.reload() }
    }

    private var lastPiece: ScoreFile? {
        guard let id = history.entries.first?.scoreId else { return nil }
        return (library.bundled + library.imported).first { $0.id == id }
    }

    private func continueCard(_ file: ScoreFile) -> some View {
        Button {
            path = [file]
        } label: {
            HStack(spacing: 16) {
                Image(systemName: "play.circle.fill").font(.system(size: 56))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Continue").font(.headline).opacity(0.85)
                    Text(file.title).font(.title2.bold()).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white)
            .padding(20)
            .frame(maxWidth: .infinity, minHeight: 100)
            .background(Style.accent.gradient, in: RoundedRectangle(cornerRadius: 24))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("continue")
    }

    private var progress: some View {
        let calendar = Calendar.current
        let today = Date()
        let minutes = Int(PracticeDays.practisedMs(history.entries, on: today, calendar: calendar) / 60_000)
        let week = PracticeDays.week(history.entries, today: today, calendar: calendar)
        let days = calendar.veryShortStandaloneWeekdaySymbols
        // Monday first, as `PracticeDays.week`.
        let labels = Array(days[1...]) + [days[0]]
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Today", systemImage: "target").font(.headline)
                Spacer()
                Text("\(min(minutes, profile.dailyGoalMinutes)) of \(profile.dailyGoalMinutes) min")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: Double(min(minutes, profile.dailyGoalMinutes)), total: Double(profile.dailyGoalMinutes))
                .tint(minutes >= profile.dailyGoalMinutes ? Style.good : Style.accent)
                .scaleEffect(y: 2)
            HStack {
                ForEach(0..<7, id: \.self) { day in
                    VStack(spacing: 4) {
                        Text(week[day] ? "⭐️" : "·")
                            .font(.title2)
                            .frame(width: 40, height: 40)
                            .background(
                                week[day] ? Style.star.opacity(0.2) : Color.secondary.opacity(0.08), in: Circle())
                        Text(labels[day]).font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Practised on \(week.filter { $0 }.count) days this week"))
        }
        .padding(20)
        .background(Style.cardBackground, in: RoundedRectangle(cornerRadius: 24))
    }

    /// Shelves from 启蒙 upwards, then "未分级 Unrated" for imported pieces; levels a parent hid are left out.
    private var shelves: [(level: Int?, items: [ScoreFile])] {
        LibraryCatalog.shelves(library.bundled + library.imported, hiding: profile.hiddenLevels) { $0.piece?.level }
    }

    private static func shelfID(_ level: Int?) -> String { "shelf-\(level.map(String.init) ?? "unrated")" }

    private func shelfView(_ level: Int?, _ files: [ScoreFile]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                LevelBadge(level: level, size: 34)
                Text(LibraryText.shelf(level)).font(.title2.bold())
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(files) { file in
                        pieceCard(file).frame(width: 190)
                    }
                }
            }
            .scrollClipDisabled()
        }
        .id(Self.shelfID(level))
        .accessibilityIdentifier(Self.shelfID(level))
    }

    private func pieceCard(_ file: ScoreFile) -> some View {
        NavigationLink(value: file) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: file.isImported ? "doc.richtext" : "music.note")
                    .font(.system(size: 32))
                    .foregroundStyle(LevelBadge.colour(file.piece?.level))
                Text(file.title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2, reservesSpace: true)
                Text(file.otherTitle ?? " ")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                StarsView(count: Stars.best(in: history.entries, scoreId: file.id), size: 18)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 160, alignment: .leading)
            .background(Style.cardBackground, in: RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("piece-\(file.id)")
    }

    private var pianoButton: some View {
        Button {
            showDevices = true
        } label: {
            switch midi.connection {
            case .connected(let device): Label(device.name, systemImage: "pianokeys.inverse")
            case .lost: Label("Piano disconnected", systemImage: "exclamationmark.triangle")
            case .none: Label("Connect piano", systemImage: "pianokeys")
            }
        }
    }
}

/// A finished kid practice (R9): stars that pop in, and whether they beat this piece's best.
struct KidResultView: View {
    let profile: Profile
    let stars: Int
    let newBest: Bool
    var onAgain: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Text(profile.picture).font(.system(size: 80))
            Text(stars > 0 ? "Well done, \(profile.nickname)!" : "Good practice, \(profile.nickname)!")
                .font(.largeTitle.bold())
                .multilineTextAlignment(.center)
            StarsView(count: stars, size: 56, animated: true)
                .accessibilityIdentifier("resultStars")
            if newBest {
                Label("New best!", systemImage: "trophy.fill")
                    .font(.title2.bold())
                    .foregroundStyle(Style.star)
                    .accessibilityIdentifier("newBest")
            }
            Spacer()
            HStack(spacing: 16) {
                Button {
                    dismiss()
                    onAgain()
                } label: {
                    Label("Again", systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity, minHeight: Style.kidTarget)
                }
                .buttonStyle(.bordered)
                Button {
                    dismiss()
                } label: {
                    Label("Done", systemImage: "checkmark")
                        .frame(maxWidth: .infinity, minHeight: Style.kidTarget)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("resultDone")
            }
            .font(.title3.bold())
            .padding(.horizontal)
        }
        .padding(24)
    }
}
