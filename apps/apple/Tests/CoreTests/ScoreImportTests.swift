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
