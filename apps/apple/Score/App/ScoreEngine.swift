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

    /// About two layout units per point keeps a staff roughly 36 pt tall on any screen.
    nonisolated static func layoutWidth(forViewWidth points: Double) -> Int {
        Int(min(2800, max(800, points * 2)) / 100) * 100
    }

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
    ///   (see `ScoreEngine.layoutWidth`) so systems break to fit the screen.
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

/// A score in the list: bundled with the app (public domain, from fixtures/scores, plus three PDMX scores
/// from fixtures/complex) or imported by the user into the app sandbox. Imported files never go into the
/// repo, CI or the IPA.
struct ScoreFile: Identifiable, Hashable, Sendable {
    let id: String
    let url: URL
    let title: String
    let format: ScoreFormat
    let isImported: Bool
    /// The credit line shown under the score and on the About screen (fixtures/complex/SOURCES.md).
    var attribution: String? = nil

    /// The built-in PDMX scores: file name, title and the work and licence from SOURCES.md.
    static let pdmx: [(name: String, title: String, work: String, licence: String)] = [
        ("fur-elise", "Für Elise (Beethoven)", "Beethoven, Bagatelle in A minor WoO 59 \"Für Elise\"", "CC0 1.0"),
        (
            "chopin-nocturne-op9-no2", "Nocturne Op. 9 No. 2 (Chopin)",
            "Chopin, Nocturne in E-flat major Op. 9 No. 2", "Public Domain Mark 1.0"
        ),
        ("satie-gymnopedie-1", "Gymnopédie No. 1 (Satie)", "Satie, Gymnopédie No. 1 (1888)", "CC0 1.0"),
    ]

    static func attribution(work: String, licence: String) -> String {
        "\(work) · from PDMX / MuseScore.com · \(licence)"
    }

    static func bundled() -> [ScoreFile] {
        simplified() + pdmxScores()
    }

    /// The PDMX files are copied to the bundle root (not `scores/`, which has a simplified `fur-elise`).
    private static func pdmxScores() -> [ScoreFile] {
        pdmx.compactMap { item in
            Bundle.main.url(forResource: item.name, withExtension: "musicxml").map { url in
                ScoreFile(
                    id: "pdmx/\(item.name)", url: url, title: item.title, format: .musicXML, isImported: false,
                    attribution: attribution(work: item.work, licence: item.licence))
            }
        }
    }

    private static func simplified() -> [ScoreFile] {
        let urls = Bundle.main.urls(forResourcesWithExtension: "musicxml", subdirectory: "scores") ?? []
        let order = ["c-major-scale", "twinkle", "ode-to-joy", "minuet-in-g", "fur-elise", "canon-in-d"]
        return
            urls
            .map { url in
                let id = url.deletingPathExtension().lastPathComponent
                let text = (try? Data(contentsOf: url)).flatMap { try? ScoreImport.decodeMusicXML($0) } ?? ""
                return ScoreFile(
                    id: id, url: url, title: ScoreImport.title(ofMusicXML: text) ?? id, format: .musicXML,
                    isImported: false)
            }
            .sorted { (order.firstIndex(of: $0.id) ?? .max, $0.id) < (order.firstIndex(of: $1.id) ?? .max, $1.id) }
    }
}
