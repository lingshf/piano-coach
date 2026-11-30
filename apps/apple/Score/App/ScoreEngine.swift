import Foundation
import Practice
import ScoreCore
import Verovio

/// A built-in score laid out by Verovio, with everything Practice and Playback need.
struct LoadedScore: Sendable {
    let id: String
    let title: String
    let pages: [ScorePage]
    let timemap: [TimemapEntry]
    let mei: MEIIndex
    let pitches: [String: UInt8]
    let layoutWidth: Int
    /// R8 performance order (repeats, jumps, graces, ornaments, tempo map) read from the MusicXML.
    /// Compressed scores have none and keep R1's written order.
    var performance: PerformanceScore? = nil

    func events(for hands: HandSelection) -> [ExpectedEvent] {
        guard let performance else {
            return ExpectedEventBuilder.build(timemap: timemap, mei: mei, pitches: pitches, hands: hands)
        }
        return PerformanceNoteIDs.resolve(
            performance.events(hands), score: performance, timemap: timemap, mei: mei, pitches: pitches)
    }

    var measureRange: ClosedRange<Int> {
        let numbers = mei.measureNumberByID.values
        return (numbers.min() ?? 1)...(numbers.max() ?? 1)
    }
}

enum ScoreLoadError: LocalizedError {
    case resourcesMissing
    case loadFailed(String)
    case noNotes
    case unsupported(String)

    var errorDescription: String? {
        switch self {
        case .resourcesMissing: "Verovio resources are missing from the app bundle."
        case .loadFailed(let log): "Verovio could not read the score. \(log)"
        case .noNotes: "The score has no notes to play."
        case .unsupported(let message): "This score's repeats can't be followed: \(message)."
        }
    }
}

/// Owns the Verovio toolkit. Verovio is not thread-safe, so all calls go through this actor.
actor ScoreEngine {
    static let shared = ScoreEngine()

    private var toolkit: UnsafeMutableRawPointer?

    /// Page height in layout units. One tall page fits the built-in scores; UI tests pass
    /// `-scorePageHeight` to split a score into several pages, as a very long score would be.
    nonisolated static var pageHeight: Int {
        let height = UserDefaults.standard.integer(forKey: "scorePageHeight")
        return height > 0 ? height : 60000
    }

    /// Same options as fixtures/tools/export_verovio.py, so note ids match the shared fixtures.
    private static func layoutOptions(width: Int) -> String {
        """
        {"xmlIdSeed": 1, "pageWidth": \(width), "pageHeight": \(pageHeight), "adjustPageHeight": true,
         "header": "none", "footer": "none", "svgViewBox": true, "breaks": "auto"}
        """
    }

    private func handle() throws -> UnsafeMutableRawPointer {
        if let toolkit { return toolkit }
        guard let data = Bundle.main.url(forResource: "VerovioData", withExtension: nil) else {
            throw ScoreLoadError.resourcesMissing
        }
        enableLog(false)
        guard let created = vrvToolkit_constructorResourcePath(data.path) else {
            throw ScoreLoadError.resourcesMissing
        }
        toolkit = created
        return created
    }

    func version() throws -> String {
        String(cString: vrvToolkit_getVersion(try handle()))
    }

    /// - Parameter width: Verovio page width in layout units. Callers derive it from the view width
    ///   (see `ScoreZoom.layoutWidth`) so systems break to fit the screen.
    func load(_ file: ScoreFile, width: Int) throws -> LoadedScore {
        let data = try Data(contentsOf: file.url)
        let tk = try handle()
        vrvToolkit_resetOptions(tk)
        _ = vrvToolkit_setOptions(tk, Self.layoutOptions(width: width))
        let loaded: Bool
        var title = file.title
        var performance: PerformanceScore?
        switch file.format {
        case .musicXML:
            let text = try ScoreImport.decodeMusicXML(data)
            performance = try Self.performance(of: text)
            // Verovio keeps a part's first <staves>; R8 reads every part with its largest count.
            loaded = vrvToolkit_loadData(tk, PerformanceScore.staffCountsUpFront(text))
            title = ScoreImport.title(ofMusicXML: text) ?? title
        case .compressed:
            loaded = data.withUnsafeBytes { buffer in
                vrvToolkit_loadZipDataBuffer(
                    tk, buffer.bindMemory(to: UInt8.self).baseAddress, Int32(buffer.count))
            }
        }
        guard loaded else {
            throw ScoreLoadError.loadFailed(String(cString: vrvToolkit_getLog(tk)))
        }
        let timemapJSON = String(
            cString: vrvToolkit_renderToTimemap(tk, #"{"includeMeasures": true, "includeRests": false}"#))
        let timemap = try TimemapEntry.decode(Data(timemapJSON.utf8))
        guard timemap.contains(where: { !($0.on ?? []).isEmpty }) else {
            throw ScoreLoadError.noNotes
        }
        let mei = try MEIIndex(mei: Data(String(cString: vrvToolkit_getMEI(tk, "{}")).utf8))

        var pitches: [String: UInt8] = [:]
        for id in Set(timemap.flatMap { $0.on ?? [] }) {
            let json = String(cString: vrvToolkit_getMIDIValuesForElement(tk, id))
            if let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
                let pitch = (object["pitch"] as? NSNumber)?.intValue, (0...127).contains(pitch)
            {
                pitches[id] = UInt8(pitch)
            }
        }

        var pages: [ScorePage] = []
        let count = vrvToolkit_getPageCount(tk)
        if count > 0 {
            for page in 1...count {
                pages.append(
                    try ScorePage(svg: Data(String(cString: vrvToolkit_renderToSVG(tk, Int32(page), false)).utf8)))
            }
        }
        return LoadedScore(
            id: file.id,
            title: title,
            pages: pages,
            timemap: timemap,
            mei: mei,
            pitches: pitches,
            layoutWidth: width,
            performance: performance
        )
    }

    /// R8 reading of a MusicXML score; an ambiguous repeat structure is rejected (R8.8).
    nonisolated static func performance(of musicXML: String) throws -> PerformanceScore? {
        do {
            return try PerformanceScore.parse(musicXML)
        } catch {
            throw ScoreLoadError.unsupported(error.message)
        }
    }
}

/// A score in the list: bundled with the app (the D12 catalog, fixtures/library/catalog.json, plus the C major
/// scale), from the private lingshf/scores checkout, or imported by the user into the app sandbox. Imported files never go into the repo, CI or the
/// IPA; their record comes from the details given on import (the `.meta.json` sidecar) and the file itself.
struct ScoreFile: Identifiable, Hashable, Sendable {
    let id: String
    let url: URL
    /// In the app's language (the catalog title), or the file's own title for an imported score.
    let title: String
    let format: ScoreFormat
    let isImported: Bool
    /// The credit line shown under the score and on the About screen (the catalog's attribution).
    var attribution: String? = nil
    /// The catalog record (or an import's): level, tags, both titles, key, metre and length.
    var piece: LibraryPiece? = nil

    /// The title in the other language, shown smaller (nil if it is the same).
    var otherTitle: String? { piece?.title.other(chinese: Self.chinese).nilIfEqual(to: title) }

    /// "C major · 4/4 · 0:32".
    var details: String {
        [piece?.key, piece?.metre, piece?.lengthText].compactMap { $0 }.joined(separator: " · ")
    }

    static var chinese: Bool { Locale.preferredLanguages.first?.hasPrefix("zh") == true }

    /// The catalog bundled from fixtures/library (nil only if the bundle is broken).
    static let catalog: LibraryCatalog? = Bundle.main.url(
        forResource: "catalog", withExtension: "json", subdirectory: "library"
    )
    .flatMap { try? Data(contentsOf: $0) }
    .flatMap { try? LibraryCatalog.parse($0) }

    /// The C major scale is a warm-up with no catalog entry; it opens level 1.
    static let scale = LibraryPiece(
        id: "c-major-scale", title: Bilingual(zh: "C大调音阶", en: "C Major Scale", pinyin: "C da diao yin jie"),
        composer: Bilingual(zh: "练习", en: "Exercise", pinyin: "lian xi"), level: 1, tags: ["five-finger", "scales"],
        key: "C major", metre: "4/4", file: "scores/c-major-scale.musicxml")

    var isPrivate: Bool { id.hasPrefix(PrivateLibrary.idPrefix) }

    static func bundled() -> [ScoreFile] {
        ([scale] + (catalog?.pieces ?? [])).compactMap(file)
    }

    /// Where a catalog piece is in the bundle. The ids of the earlier built-in scores stay as they were, so
    /// their history and stars carry over: `scores/x` is `x`, and the PDMX scores (copied to the bundle root,
    /// as `scores/` has a simplified `fur-elise`) are `pdmx/x`.
    private static func file(_ piece: LibraryPiece) -> ScoreFile? {
        guard piece.source == "bundled", let path = piece.file else {
            return nil
        }
        let name = (path as NSString).lastPathComponent
        let stem = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        let (id, directory): (String, String?) =
            switch (path as NSString).deletingLastPathComponent {
            case "scores": (stem, "scores")
            case "complex/scores": ("pdmx/\(stem)", nil)
            default: (piece.id, "library/scores")
            }
        guard let url = Bundle.main.url(forResource: stem, withExtension: ext, subdirectory: directory),
            let format = ScoreFormat(rawValue: ext.lowercased())
        else {
            return nil
        }
        return ScoreFile(
            id: id, url: url, title: piece.title.inLanguage(chinese: chinese), format: format, isImported: false,
            attribution: piece.attribution, piece: piece)
    }
}

extension String {
    fileprivate func nilIfEqual(to other: String) -> String? { isEmpty || self == other ? nil : self }
}

extension ScoreFile {
    // In an extension so the memberwise initializer stays available.
    /// A piece from the private lingshf/scores checkout, read in place (`PrivateLibrary`).
    init?(private source: PrivatePiece) {
        guard let format = ScoreFormat(rawValue: source.url.pathExtension.lowercased()) else {
            return nil
        }
        self.init(
            id: source.id, url: source.url, title: source.piece.title.inLanguage(chinese: Self.chinese),
            format: format, isImported: false, attribution: source.piece.attribution, piece: source.piece)
    }
}
