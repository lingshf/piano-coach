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

    func events(for hands: HandSelection) -> [ExpectedEvent] {
        ExpectedEventBuilder.build(timemap: timemap, mei: mei, pitches: pitches, hands: hands)
    }

    var measureRange: ClosedRange<Int> {
        let numbers = mei.measureNumberByID.values
        return (numbers.min() ?? 1)...(numbers.max() ?? 1)
    }
}

enum ScoreLoadError: LocalizedError {
    case resourcesMissing
    case loadFailed(String)

    var errorDescription: String? {
        switch self {
        case .resourcesMissing: "Verovio resources are missing from the app bundle."
        case .loadFailed(let log): "Verovio could not read the score. \(log)"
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

    /// Same options as fixtures/tools/export_verovio.py, so note ids match the shared fixtures.
    private static func layoutOptions(width: Int) -> String {
        """
        {"xmlIdSeed": 1, "pageWidth": \(width), "pageHeight": 60000, "adjustPageHeight": true,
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
    func load(id: String, musicXML: String, width: Int) throws -> LoadedScore {
        let tk = try handle()
        vrvToolkit_resetOptions(tk)
        _ = vrvToolkit_setOptions(tk, Self.layoutOptions(width: width))
        guard vrvToolkit_loadData(tk, musicXML) else {
            throw ScoreLoadError.loadFailed(String(cString: vrvToolkit_getLog(tk)))
        }
        let timemapJSON = String(
            cString: vrvToolkit_renderToTimemap(tk, #"{"includeMeasures": true, "includeRests": false}"#))
        let timemap = try TimemapEntry.decode(Data(timemapJSON.utf8))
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
            id: id,
            title: Self.title(of: musicXML) ?? id,
            pages: pages,
            timemap: timemap,
            mei: mei,
            pitches: pitches,
            layoutWidth: width
        )
    }

    private static func title(of musicXML: String) -> String? {
        for tag in ["work-title", "movement-title"] {
            if let start = musicXML.range(of: "<\(tag)>"),
                let end = musicXML.range(of: "</\(tag)>", range: start.upperBound..<musicXML.endIndex)
            {
                let title = musicXML[start.upperBound..<end.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
                if !title.isEmpty { return title }
            }
        }
        return nil
    }
}

/// The scores bundled with the app (copied from fixtures/scores).
struct ScoreFile: Identifiable, Hashable, Sendable {
    let id: String
    let url: URL
    let title: String

    static func bundled() -> [ScoreFile] {
        let urls = Bundle.main.urls(forResourcesWithExtension: "musicxml", subdirectory: "scores") ?? []
        let order = ["c-major-scale", "twinkle", "ode-to-joy", "minuet-in-g"]
        return
            urls
            .map { url in
                let id = url.deletingPathExtension().lastPathComponent
                let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
                let title =
                    text.range(of: "<work-title>").flatMap { start in
                        text.range(of: "</work-title>", range: start.upperBound..<text.endIndex).map {
                            String(text[start.upperBound..<$0.lowerBound])
                        }
                    } ?? id
                return ScoreFile(id: id, url: url, title: title)
            }
            .sorted { (order.firstIndex(of: $0.id) ?? .max, $0.id) < (order.firstIndex(of: $1.id) ?? .max, $1.id) }
    }
}
