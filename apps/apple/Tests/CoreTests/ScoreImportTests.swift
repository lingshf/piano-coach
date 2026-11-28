import Foundation
import ScoreCore
import Testing

@Suite("Score import (A9)")
struct ScoreImportTests {
    @Test(arguments: Fixtures.scores)
    func bundledScoresAreMusicXML(score: String) throws {
        let data = try Fixtures.data("scores/\(score).musicxml")
        #expect(try ScoreImport.format(of: data) == .musicXML)
        let text = try #require(String(data: data, encoding: .utf8))
        #expect(ScoreImport.title(ofMusicXML: text)?.isEmpty == false)
    }

    @Test func detectsByContentNotName() throws {
        #expect(try ScoreImport.format(of: Data([0x50, 0x4B, 0x03, 0x04, 0, 0])) == .compressed)
        let timewise = Data(#"<?xml version="1.0"?><score-timewise version="4.0"/>"#.utf8)
        #expect(try ScoreImport.format(of: timewise) == .musicXML)
        let utf16 = try #require("<score-partwise/>".data(using: .utf16))
        #expect(try ScoreImport.format(of: utf16) == .musicXML)
        #expect(throws: ScoreImportError.notMusicXML) { try ScoreImport.format(of: Data("<html></html>".utf8)) }
        #expect(throws: ScoreImportError.empty) { try ScoreImport.format(of: Data()) }
        #expect(throws: ScoreImportError.tooLarge) {
            try ScoreImport.format(of: Data(count: ScoreImport.maxBytes + 1))
        }
    }

    /// The text handed to Verovio must be the same whatever the file's Unicode encoding (A9 review).
    @Test func utf16AndBOMScoresDecodeToTheSameText() throws {
        let data = try Fixtures.data("scores/\(Fixtures.scores[0]).musicxml")
        let utf8 = try ScoreImport.decodeMusicXML(data)
        #expect(utf8.contains("<score-partwise"))
        let body = try #require(String(data: data, encoding: .utf8))
        let le = Data([0xFF, 0xFE]) + (body.data(using: .utf16LittleEndian) ?? Data())
        let be = Data([0xFE, 0xFF]) + (body.data(using: .utf16BigEndian) ?? Data())
        let bom = Data([0xEF, 0xBB, 0xBF]) + data
        for variant in [le, be, bom] {
            let text = try ScoreImport.decodeMusicXML(variant)
            #expect(!text.contains("\u{0}"))
            #expect(text == utf8)
            #expect(try ScoreImport.format(of: variant) == .musicXML)
        }
        let declared =
            Data([0xFF, 0xFE]) + #"<?xml version="1.0" encoding="UTF-16"?><score-partwise/>"#.data(
                using: .utf16LittleEndian)!
        #expect(try ScoreImport.decodeMusicXML(declared) == #"<?xml version="1.0" encoding="UTF-8"?><score-partwise/>"#)
        #expect(throws: ScoreImportError.notMusicXML) {
            try ScoreImport.decodeMusicXML(Data([0x3C, 0x73, 0xFF, 0xFE, 0x3E]))
        }
        #expect(throws: ScoreImportError.notMusicXML) {
            try ScoreImport.format(of: Data("<score-partwise/>".utf16.flatMap { [UInt8($0), 0] }))
        }
    }

    @Test func boundedReadStopsAtTheLimit() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "bounded-\(UUID().uuidString).bin")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data(count: 1025).write(to: url)
        #expect(throws: ScoreImportError.tooLarge) { try ScoreImport.readBounded(from: url, limit: 1024) }
        #expect(try ScoreImport.readBounded(from: url, limit: 1025).count == 1025)
    }

    @Test func storedNamesAreSafeAndUnique() {
        #expect(ScoreImport.storedName(original: "Bach.xml", format: .musicXML, existing: []) == "Bach.musicxml")
        #expect(
            ScoreImport.storedName(original: "Bach.mxl", format: .musicXML, existing: ["bach.musicxml"])
                == "Bach 2.musicxml")
        #expect(
            ScoreImport.storedName(original: "Bach", format: .compressed, existing: ["Bach.mxl", "Bach 2.mxl"])
                == "Bach 3.mxl")
        #expect(ScoreImport.storedName(original: "../../etc/x.xml", format: .musicXML, existing: []) == "x.musicxml")
        #expect(ScoreImport.storedName(original: ".hidden", format: .musicXML, existing: []) == "hidden.musicxml")
        #expect(ScoreImport.storedName(original: "...", format: .compressed, existing: []) == "Score.mxl")
        #expect(ScoreImport.storedName(original: "a:\u{0}b.xml", format: .musicXML, existing: []) == "ab.musicxml")
    }
}
