import Foundation

/// One finished practice session as kept on the device (R4.4). Wait-mode fields (`goal`, `passes`,
/// `cleanPasses`, `goalReached`) are `nil` for tempo sessions; `tempoPercent` and `timing` are `nil`
/// for wait sessions. `section == nil` is the whole score.
public struct HistoryEntry: Sendable, Equatable, Codable, Identifiable {
    public enum Mode: String, Sendable, Codable {
        case wait, tempo
    }

    public struct Timing: Sendable, Equatable, Codable {
        public var onTime: Int
        public var early: Int
        public var late: Int
        public var missed: Int
        public var meanOffsetMs: Double
    }

    public var id: String
    public var scoreId: String
    public var scoreTitle: String
    public var mode: Mode
    public var hands: HandSelection
    public var section: Section?
    public var goal: Int?
    public var passes: Int?
    public var cleanPasses: Int?
    public var goalReached: Bool?
    public var tempoPercent: Int?
    public var timing: Timing?
    public var totalEvents: Int
    public var completedEvents: Int
    /// `nil` in entries saved before stars (R9); `Stars.of` then derives it from `accuracy`.
    public var firstTryEvents: Int?
    public var accuracy: Double
    public var wrongNotes: Int
    /// When the session finished, epoch milliseconds.
    public var finishedAtMs: Int64
    /// Practice time without pauses, as in the report.
    public var durationMs: Int64
    /// A tempo-ladder session's steps and outcome (R11.7); `nil` for other sessions and in older entries. Its
    /// `tempoPercent` is the ladder's target and the counts are summed over the finished passes.
    public var ladder: TempoLadder.Record?
    /// A chunked wait-mode session's steps and outcome (R12.8); `nil` for other sessions and in older entries. Its
    /// counts are summed over every pass of every step.
    public var chunks: ChunkProgress.Record?
    /// A hands-in-turn wait-mode session's stages and outcome (R13.7); `nil` for other sessions and in older
    /// entries. It is saved with both hands and its counts are summed over every pass of every stage.
    public var handsInTurn: HandsProgress.Record?
    /// Every wrong note counted per written measure (R10.2), ascending by measure; empty for a clean session and
    /// for entries saved before mistake hotspots, which count nothing.
    @EmptyWhenMissing public var measureMistakes: [MeasureErrors]
}

/// A list field added after entries were first saved: older entries without it decode as empty.
@propertyWrapper
public struct EmptyWhenMissing<Element: Codable & Sendable & Equatable>: Codable, Sendable, Equatable {
    public var wrappedValue: [Element]

    public init(wrappedValue: [Element]) {
        self.wrappedValue = wrappedValue
    }

    public init(from decoder: Decoder) throws {
        wrappedValue = try decoder.singleValueContainer().decode([Element].self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(wrappedValue)
    }
}

extension KeyedDecodingContainer {
    /// Used by the synthesized decoders: a missing key is an empty list rather than an error.
    func decode<Element>(
        _ type: EmptyWhenMissing<Element>.Type, forKey key: Key
    ) throws -> EmptyWhenMissing<Element> {
        try decodeIfPresent(type, forKey: key) ?? EmptyWhenMissing(wrappedValue: [])
    }
}

/// Practice history rules (R4.4): finished reports only, kept on the device, never uploaded. Free of
/// UI and storage so it is unit tested; the app reads and writes the file through `HistoryFile`.
public enum PracticeHistory {
    public static let maxEntries = 1000
    static let version = 1

    /// Where a finished session was practised.
    public struct Context: Sendable, Equatable {
        public var scoreId: String
        public var scoreTitle: String
        public var hands: HandSelection
        public var section: Section?

        public init(scoreId: String, scoreTitle: String, hands: HandSelection, section: Section?) {
            self.scoreId = scoreId
            self.scoreTitle = scoreTitle
            self.hands = hands
            self.section = section
        }
    }

    /// The entry for a wait-mode report that finished or was ended after at least one completed pass
    /// (R9.1), or `nil` otherwise. A chunked session passes its passes together (`ChunkSession.report`) and its
    /// `chunks` record (R12.8); a hands-in-turn one (`HandsSession.report`) its `handsInTurn` record (R13.7).
    public static func entry(
        id: String, context: Context, goal: Int, report: PracticeReport, chunks: ChunkProgress.Record? = nil,
        handsInTurn: HandsProgress.Record? = nil, finishedAtMs: Int64
    ) -> HistoryEntry? {
        guard report.finished || !report.passes.isEmpty else { return nil }
        return HistoryEntry(
            id: id, scoreId: context.scoreId, scoreTitle: context.scoreTitle, mode: .wait, hands: context.hands,
            section: context.section, goal: goal, passes: report.passes.count,
            cleanPasses: report.passes.filter(\.clean).count, goalReached: report.goalReached, tempoPercent: nil,
            timing: nil, totalEvents: report.totalEvents, completedEvents: report.completedEvents,
            firstTryEvents: report.firstTryEvents, accuracy: report.accuracy, wrongNotes: report.wrongNoteCount,
            finishedAtMs: finishedAtMs, durationMs: report.elapsedMs, chunks: chunks, handsInTurn: handsInTurn,
            measureMistakes: measureMistakes(report.measureErrors))
    }

    /// The entry for a finished tempo-mode report, or `nil` if the session has not finished. A tempo-ladder
    /// session passes its finished passes together (`TempoReport.combining`) and its `ladder` record.
    public static func entry(
        id: String, context: Context, tempoPercent: Int, report: TempoReport, ladder: TempoLadder.Record? = nil,
        finishedAtMs: Int64
    ) -> HistoryEntry? {
        guard report.finished else { return nil }
        let t = report.timing
        return HistoryEntry(
            id: id, scoreId: context.scoreId, scoreTitle: context.scoreTitle, mode: .tempo, hands: context.hands,
            section: context.section, goal: nil, passes: nil, cleanPasses: nil, goalReached: nil,
            tempoPercent: tempoPercent,
            timing: .init(
                onTime: t.onTime, early: t.early, late: t.late, missed: t.missed, meanOffsetMs: t.meanOffsetMs),
            totalEvents: report.totalEvents, completedEvents: report.completedEvents,
            firstTryEvents: report.firstTryEvents, accuracy: report.accuracy,
            wrongNotes: report.wrongNoteCount, finishedAtMs: finishedAtMs,
            durationMs: Int64(report.elapsedMs.rounded()), ladder: ladder,
            measureMistakes: measureMistakes(report.measureErrors))
    }

    /// The step a new tempo-ladder session of `scoreId` starts on: the `endStep` of the latest saved ladder session
    /// in `entries` (one profile's history), or 1 when there is none (R11.5).
    public static func ladderStartStep(in entries: [HistoryEntry], scoreId: String) -> Int {
        newestFirst(entries).first { $0.scoreId == scoreId && $0.ladder != nil }?.ladder?.endStep ?? 1
    }

    /// R10.2: all of a session's counts, ascending by measure; measures without a wrong note are left out.
    static func measureMistakes(_ measureErrors: [MeasureErrors]) -> [MeasureErrors] {
        measureErrors.filter { $0.errors > 0 }.sorted { $0.measure < $1.measure }
    }

    /// R10.3 cumulative view: the counts of every saved session of `scoreId` in `entries` (one profile's history),
    /// with any hands, section or mode. An entry saved without counts adds nothing.
    public static func measureMistakes(_ entries: [HistoryEntry], scoreId: String) -> [[MeasureErrors]] {
        entries.filter { $0.scoreId == scoreId }.map(\.measureMistakes)
    }

    /// `entries` plus `entry` (replacing one with the same id), newest first; only the newest
    /// `maxEntries` are kept.
    public static func adding(_ entry: HistoryEntry, to entries: [HistoryEntry]) -> [HistoryEntry] {
        Array(newestFirst(entries.filter { $0.id != entry.id } + [entry]).prefix(maxEntries))
    }

    /// Newest first; equal times by id so the order is stable.
    public static func newestFirst(_ entries: [HistoryEntry]) -> [HistoryEntry] {
        entries.sorted { ($0.finishedAtMs, $1.id) > ($1.finishedAtMs, $0.id) }
    }

    public static func encode(_ entries: [HistoryEntry]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(File(version: version, entries: entries))
    }

    /// The entries in `data`; throws `HistoryFileError.unreadable` if it is not a history file of this version.
    public static func decode(_ data: Data) throws -> [HistoryEntry] {
        guard let file = try? JSONDecoder().decode(File.self, from: data), file.version == version else {
            throw HistoryFileError.unreadable
        }
        return file.entries
    }

    private struct File: Codable {
        var version: Int
        var entries: [HistoryEntry]
    }
}

/// The history the app shows and saves. Until the saved file has been read, new sessions and removals
/// are kept here and merged in when it arrives, so an early delete or clear is never undone and an old
/// file is never overwritten before it was read (or set aside).
public struct HistoryBook: Sendable, Equatable {
    public enum State: Sendable, Equatable {
        case loading
        case ready
        /// The saved file could not be read and is still in place: nothing is written over it.
        case readOnly
    }

    public private(set) var entries: [HistoryEntry] = []
    public private(set) var state: State = .loading
    private var removedIds: Set<String> = []
    private var removedScores: Set<String> = []
    private var clearedAll = false

    public init() {}

    /// Whether the entries may be written to the file now.
    public var canSave: Bool { state == .ready }

    public mutating func add(_ entry: HistoryEntry) {
        entries = PracticeHistory.adding(entry, to: entries)
    }

    public mutating func delete(id: String) {
        if state == .loading { removedIds.insert(id) }
        entries.removeAll { $0.id == id }
    }

    /// Removes the entries of one score (e.g. a deleted imported score).
    public mutating func clear(scoreId: String) {
        if state == .loading { removedScores.insert(scoreId) }
        entries.removeAll { $0.scoreId == scoreId }
    }

    public mutating func clearAll() {
        if state == .loading { clearedAll = true }
        entries = []
    }

    /// Merges the saved entries with what happened while loading. Returns `true` if the merged
    /// history differs from the file and should be saved.
    @discardableResult
    public mutating func loaded(_ saved: [HistoryEntry]) -> Bool {
        let kept =
            clearedAll
            ? [] : saved.filter { !removedIds.contains($0.id) && !removedScores.contains($0.scoreId) }
        let merged = entries.reduce(Array(PracticeHistory.newestFirst(kept).prefix(PracticeHistory.maxEntries))) {
            PracticeHistory.adding($1, to: $0)
        }
        let changed = merged != PracticeHistory.newestFirst(saved)
        entries = merged
        finishLoading(.ready)
        return changed
    }

    /// The saved file was unreadable. If it was moved aside a new history starts (`ready`); otherwise
    /// it stays untouched (`readOnly`). Returns `true` if there is something new to save.
    @discardableResult
    public mutating func loadFailed(setAside: Bool) -> Bool {
        finishLoading(setAside ? .ready : .readOnly)
        return setAside && !entries.isEmpty
    }

    /// The history directory could not be kept private (e.g. excluded from backups): stop saving and
    /// keep what is on file untouched.
    public mutating func storageUnavailable() {
        finishLoading(.readOnly)
    }

    private mutating func finishLoading(_ state: State) {
        self.state = state
        removedIds = []
        removedScores = []
        clearedAll = false
    }
}

public enum HistoryFileError: Error, Equatable {
    /// The file is not a practice history.
    case unreadable
    /// The file is not a practice history; it was renamed to `keptAs` and a new one may be written.
    case setAside(keptAs: String)
    /// The directory could not be created or kept private (`reason`); nothing was read or written.
    case unprotected(reason: String)
}

/// `history.json` in an app-private directory. Saves write a whole new file that atomically replaces
/// the old one, so a crash never leaves half a file. An unreadable file is renamed to
/// `history.json.unreadable` (or `.unreadable-N` if taken), never silently overwritten. Before every
/// read and write the directory is created if needed and `protect` is applied to it (the app excludes
/// it from backups); if that fails nothing is read or written.
public struct HistoryFile: Sendable {
    public let url: URL
    private let protect: @Sendable (URL) throws -> Void

    public init(url: URL, protect: @escaping @Sendable (URL) throws -> Void = { _ in }) {
        self.url = url
        self.protect = protect
    }

    /// The saved entries; empty if there is no file yet.
    public func load() throws -> [HistoryEntry] {
        try prepare()
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let data = try Data(contentsOf: url)
        do {
            return try PracticeHistory.decode(data)
        } catch {
            let existing = Set((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
            let aside = Self.asideName(for: url.lastPathComponent, existing: existing)
            do {
                try FileManager.default.moveItem(at: url, to: directory.appending(path: aside))
            } catch {
                throw HistoryFileError.unreadable
            }
            throw HistoryFileError.setAside(keptAs: aside)
        }
    }

    public func save(_ entries: [HistoryEntry]) throws {
        try prepare()
        #if os(iOS)
            try PracticeHistory.encode(entries).write(to: url, options: [.atomic, .completeFileProtection])
        #else
            try PracticeHistory.encode(entries).write(to: url, options: .atomic)
        #endif
    }

    private var directory: URL { url.deletingLastPathComponent() }

    private func prepare() throws {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try protect(directory)
        } catch {
            throw HistoryFileError.unprotected(reason: error.localizedDescription)
        }
    }

    /// The first free recovery name; earlier recovery copies are kept.
    static func asideName(for name: String, existing: Set<String>) -> String {
        var candidate = "\(name).unreadable"
        var n = 1
        while existing.contains(candidate) {
            candidate = "\(name).unreadable-\(n)"
            n += 1
        }
        return candidate
    }
}
