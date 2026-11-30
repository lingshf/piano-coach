import Foundation
import Practice
import Testing

@testable import ScoreCore

/// Import details (docs/ux.md "Library"): the facts read from the file, the sidecar, the all-or-nothing store and
/// the startup sweep. Same rules as the Windows app.
@Suite("Score import details")
struct ScoreImportStoreTests {
    private static func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "import-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func files(_ directory: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).sorted()
    }

    /// Circle-of-fifths position of "F# minor" (relative keys share one), as in validate_library.py.
    private static func fifths(_ key: String) -> Int {
        let parts = key.split(separator: " ")
        let tonic = Array(parts[0])
        var pc = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11][String(tonic[0])]!
        pc += tonic.count > 1 ? (tonic[1] == "#" ? 1 : -1) : 0
        if parts[1] == "minor" {
            pc += 3
        }
        let f = ((pc % 12 + 12) % 12) * 7 % 12
        return f > 6 ? f - 12 : f
    }

    @Test func factsMatchTheCatalogForEveryBundledPiece() throws {
        let catalog = try LibraryCatalog.parse(Fixtures.data("library/catalog.json"))
        let bundled = catalog.pieces.filter { $0.source == "bundled" }
        let raw = (try Fixtures.json("library/catalog.json") as! [String: Any])["pieces"] as! [[String: Any]]
        #expect(bundled.count >= 30)
        for piece in bundled {
            let entry = raw.first { $0["id"] as? String == piece.id }!
            let text = try ScoreImport.decodeMusicXML(Fixtures.data(piece.file!))
            let f = ScoreFacts.read(musicXML: text)
            #expect(f.tempo == (entry["tempo"] as! NSNumber).doubleValue, "\(piece.id)")
            #expect(f.measures == entry["measures"] as! Int, "\(piece.id)")
            #expect(f.metre == piece.metre, "\(piece.id)")
            #expect(Self.fifths(f.key) == Self.fifths(piece.key!), "\(piece.id): \(f.key) vs \(piece.key!)")
            let seconds = Double(f.durationSeconds)
            #expect(abs(seconds - piece.durationSeconds!) <= max(5, 0.1 * seconds), "\(piece.id): \(seconds) s")
        }
    }

    @Test func factsComeFromTheFileNotDefaults() {
        let xml = """
            <?xml version="1.0" encoding="UTF-8"?>
            <score-partwise version="4.0">
              <work><work-title>Slow Song</work-title></work>
              <identification><creator type="lyricist">Someone</creator><creator type="composer">Anna Example</creator></identification>
              <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
              <part id="P1">
                <measure number="1">
                  <attributes><divisions>1</divisions><key><fifths>-1</fifths><mode>minor</mode></key><time><beats>3</beats><beat-type>4</beat-type></time></attributes>
                  <direction><sound tempo="90"/></direction>
                  <note><pitch><step>D</step><octave>4</octave></pitch><duration>3</duration><type>half</type><dot/></note>
                </measure>
                <measure number="2"><note><pitch><step>A</step><octave>4</octave></pitch><duration>3</duration><type>half</type><dot/></note></measure>
              </part>
            </score-partwise>
            """
        #expect(
            ScoreFacts.read(musicXML: xml)
                == ScoreFacts(
                    title: "Slow Song", composer: "Anna Example", key: "D minor", metre: "3/4", tempo: 90, measures: 2,
                    durationSeconds: 4))
        #expect(ScoreFacts.read(musicXML: "<not xml").measures == 0)
    }

    @Test func tagsTitlesAndThePieceOfAnImport() {
        #expect(
            ScoreMeta.parseTags("Folk, Hands together；儿歌, folk,, C-Major!") == ["folk", "hands-together", "c-major"])
        #expect(ScoreMeta.prefill("小星星 / Twinkle") == Bilingual(zh: "小星星", en: "Twinkle"))
        #expect(ScoreMeta.prefill(" 茉莉花 ") == Bilingual(zh: "茉莉花", en: ""))
        #expect(ScoreMeta.prefill("Minuet") == Bilingual(zh: "", en: "Minuet"))

        let facts = ScoreFacts(
            title: "Minuet", composer: "Anna Example", key: "G major", metre: "3/4", tempo: 120, measures: 32,
            durationSeconds: 64)
        let meta = ScoreMeta(
            title: Bilingual(zh: "", en: "My Minuet"), composer: Bilingual(zh: "", en: "Anna Example"), level: 2,
            tags: ["baroque"])
        let piece = ScoreMeta.piece(id: "imported/a.musicxml", meta: meta, facts: facts, fileName: "a")
        #expect(piece.title == Bilingual(zh: "My Minuet", en: "My Minuet"))
        #expect((piece.level, piece.tags, piece.key, piece.metre) == (2, ["baroque"], "G major", "3/4"))
        #expect(piece.length == .medium)
        #expect(LibrarySearch.matches("anna example", piece: piece))
        let old = ScoreMeta.piece(id: "imported/b.mxl", meta: nil, facts: nil, fileName: "b")
        #expect((old.title.en, old.level, old.length) == ("b", nil, nil))
    }

    @Test func storeCommitsTheSidecarThenTheScoreAndNeverOverwrites() throws {
        let dir = try Self.temporaryDirectory()
        let meta = ScoreMeta(title: Bilingual(zh: "小步舞曲", en: "Minuet"), level: 3, tags: ["baroque"])
        let data = Data("<score-partwise/>".utf8)
        #expect(
            try ScoreImport.store(directory: dir, originalName: "Minuet.xml", format: .musicXML, data: data, meta: meta)
                == "Minuet.musicxml")
        #expect(
            try ScoreImport.store(directory: dir, originalName: "Minuet.xml", format: .musicXML, data: data, meta: meta)
                == "Minuet 2.musicxml")
        // A sidecar alone (an import in progress) reserves its score's name.
        try Data("{}".utf8).write(to: dir.appending(path: "Song.meta.json"))
        #expect(
            try ScoreImport.store(directory: dir, originalName: "Song.mxl", format: .compressed, data: data, meta: nil)
                == "Song 2.mxl")
        #expect(
            Self.files(dir) == [
                "Minuet 2.meta.json", "Minuet 2.musicxml", "Minuet.meta.json", "Minuet.musicxml", "Song 2.mxl",
                "Song.meta.json",
            ])
        let saved = try #require(ScoreMeta.decode(Data(contentsOf: dir.appending(path: "Minuet.meta.json"))))
        #expect(saved == meta)
        #expect(saved.source == "imported" && saved.origin == "musicxml" && saved.schemaVersion == 1)
    }

    @Test func aFailedImportLeavesNothing() throws {
        let dir = try Self.temporaryDirectory()
        let data = Data("<score-partwise/>".utf8)
        let meta = ScoreMeta(title: Bilingual(zh: "", en: "Minuet"))
        #expect(throws: CocoaError.self) {
            try ScoreImport.store(
                directory: dir, originalName: "Minuet.musicxml", format: .musicXML, data: data, meta: meta, options: [],
                moveScore: { _, _ in throw CocoaError(.fileWriteNoPermission) })
        }
        #expect(Self.files(dir).isEmpty)
        #expect(throws: ScoreImport.StoreError.invalidLevel) {
            try ScoreImport.store(
                directory: dir, originalName: "Minuet.musicxml", format: .musicXML, data: data,
                meta: ScoreMeta(title: meta.title, level: 7))
        }
        #expect(Self.files(dir).isEmpty)
    }

    @Test func sameNameImportsAtOnceAllSucceedUnderTheirOwnNames() throws {
        let dir = try Self.temporaryDirectory()
        let lock = NSLock()
        nonisolated(unsafe) var results: [Result<String, Error>] = []
        DispatchQueue.concurrentPerform(iterations: 8) { i in
            let meta = ScoreMeta(title: Bilingual(zh: "", en: "Song \(i)"))
            let result = Result {
                try ScoreImport.store(
                    directory: dir, originalName: "Song.musicxml", format: .musicXML, data: Data("\(i)".utf8),
                    meta: meta)
            }
            lock.withLock { results.append(result) }
        }
        let names = try results.map { try $0.get() }
        #expect(Set(names).count == 8)
        for name in names {
            let content = String(decoding: try Data(contentsOf: dir.appending(path: name)), as: UTF8.self)
            let meta = try #require(ScoreMeta.decode(Data(contentsOf: dir.appending(path: ScoreMeta.name(for: name)))))
            #expect(meta.title.en == "Song \(content)", "\(name) has another import's details")
        }
        #expect(Self.files(dir).count == 16)
    }

    @Test func sweepRemovesWhatAnInterruptedImportLeft() throws {
        let dir = try Self.temporaryDirectory()
        for name in [
            "~import-1.partial", "Song.meta.json.2.partial", "Orphan.meta.json", "Kept.musicxml", "Kept.meta.json",
            "Old.mxl", "Packed.mxl", "Packed.meta.json",
        ] {
            try Data("x".utf8).write(to: dir.appending(path: name))
        }
        #expect(
            Set(ScoreImport.sweep(directory: dir)) == [
                "~import-1.partial", "Song.meta.json.2.partial", "Orphan.meta.json",
            ])
        #expect(Self.files(dir) == ["Kept.meta.json", "Kept.musicxml", "Old.mxl", "Packed.meta.json", "Packed.mxl"])
    }

    /// A zip with the given entries; `deflated` entries are marked as method 8 with `stored` as their bytes.
    private static func zip(_ entries: [(name: String, data: Data, deflated: Bool)]) -> Data {
        var out: [UInt8] = []
        var central: [UInt8] = []
        func le(_ v: Int, _ n: Int) -> [UInt8] { (0..<n).map { UInt8((v >> (8 * $0)) & 0xFF) } }
        for e in entries {
            let offset = out.count
            let name = Array(e.name.utf8)
            var header = le(e.deflated ? 8 : 0, 2)
            header += le(0, 8)
            header += le(e.data.count, 4)
            header += le(e.data.count, 4)
            out += le(0x0403_4B50, 4)
            out += le(20, 4)
            out += header
            out += le(name.count, 2)
            out += le(0, 2)
            out += name
            out += Array(e.data)
            central += le(0x0201_4B50, 4)
            central += le(20, 2)
            central += le(20, 2)
            central += le(0, 2)
            central += header
            central += le(name.count, 2)
            central += le(0, 12)
            central += le(offset, 4)
            central += name
        }
        let start = out.count
        out += central
        out += le(0x0605_4B50, 4)
        out += le(0, 4)
        out += le(entries.count, 2)
        out += le(entries.count, 2)
        out += le(central.count, 4)
        out += le(start, 4)
        out += le(0, 2)
        return Data(out)
    }

    @Test func unpacksTheRootFileOfACompressedScore() throws {
        let container = Data(
            #"<?xml version="1.0"?><container><rootfiles><rootfile full-path="music/song.xml"/></rootfiles></container>"#
                .utf8)
        let score = Data(#"<?xml version="1.0" encoding="UTF-8"?><score-partwise version="4.0"/>"#.utf8)
        let stored = Self.zip([
            ("META-INF/container.xml", container, false), ("other.xml", Data("<x/>".utf8), false),
            ("music/song.xml", score, false),
        ])
        #expect(
            try ScoreImport.unpackMXL(stored) { _, _ in
                Issue.record("nothing is deflated")
                return Data()
            }.contains("<score-partwise"))

        var asked: [Int] = []
        let deflated = Self.zip([("song.musicxml", score, true)])
        #expect(
            try ScoreImport.unpackMXL(deflated) { raw, size in
                asked.append(size)
                return raw
            }.contains("<score-partwise"))
        #expect(asked == [score.count])

        #expect(throws: ScoreImportError.notMusicXML) {
            try ScoreImport.unpackMXL(Self.zip([("readme.txt", Data("hi".utf8), false)])) { raw, _ in raw }
        }
        #expect(throws: ScoreImportError.notMusicXML) {
            try ScoreImport.unpackMXL(Data([0x50, 0x4B, 0x03, 0x04, 0, 0])) { raw, _ in raw }
        }
    }
}
