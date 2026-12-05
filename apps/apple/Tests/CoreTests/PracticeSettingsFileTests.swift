import Foundation
import Testing

@testable import Practice

@Suite("A32 practice settings per piece")
struct PracticeSettingsFileTests {
    private static func directory() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "piece-settings-\(UUID().uuidString)")
    }

    @Test func everySettingOfEveryPieceComesBackAfterARestart() throws {
        let dir = Self.directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        var inTurn = PracticeSettings(
            hands: .left, section: Section(from: 5, to: 3, fromOccurrence: 2), mode: .wait, tempoPercent: 65,
            metronome: true, goal: 4)
        inTurn.setHandsInTurn(true)
        var chunks = PracticeSettings(hands: .right, mode: .wait)
        chunks.setChunks(true)
        let pieces = [
            "twinkle": inTurn,
            "ode": PracticeSettings(hands: .both, mode: .tempo, tempoPercent: 75, tempoLadder: true),
            "minuet": chunks,
        ]
        let file = PracticeSettingsFile(url: dir.appending(path: "settings-default.json"))
        #expect(try file.load().isEmpty)
        try file.save(pieces)
        // A new file value stands for the next launch.
        let restored = try PracticeSettingsFile(url: file.url).load()
        #expect(restored == pieces)
        #expect(restored["twinkle"]?.inTurn == true && restored["twinkle"]?.hands == .left)
        #expect(restored["minuet"]?.chunking == true && restored["ode"]?.laddering == true)
    }

    @Test func aPieceThatCannotBeReadOpensWithTheDefaultsAndOlderSettingsAreOff() throws {
        let data = Data(
            """
            {"version":1,"pieces":{\
            "bad":{"hands":"sideways","mode":"wait","tempoPercent":100,"goal":3},\
            "old":{"hands":"right","mode":"tempo","tempoPercent":90,"goal":3},\
            "list":[1]}}
            """.utf8)
        let pieces = try PracticeSettingsFile.decode(data)
        #expect(pieces == ["old": PracticeSettings(hands: .right, mode: .tempo, tempoPercent: 90, goal: 3)])
        #expect(throws: HistoryFileError.unreadable) {
            try PracticeSettingsFile.decode(Data(#"{"version":2,"pieces":{}}"#.utf8))
        }
    }

    @Test func anUnreadableFileIsKeptAsideAndNeverWrittenOver() throws {
        let dir = Self.directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = PracticeSettingsFile(url: dir.appending(path: "settings-default.json"))
        try Data("not json".utf8).write(to: file.url)
        #expect(throws: HistoryFileError.setAside(keptAs: "settings-default.json.unreadable")) {
            try file.load()
        }
        let kept = try Data(contentsOf: dir.appending(path: "settings-default.json.unreadable"))
        #expect(String(decoding: kept, as: UTF8.self) == "not json")
        #expect(try file.load().isEmpty)
    }

    @Test func aDeletedProfileTakesItsSettingsAlong() throws {
        let dir = Self.directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ProfileStore(directory: dir)
        _ = try store.load()
        let (_, mia) = try store.create(nickname: "Mia", picture: "🐰")
        let settings = ["twinkle": PracticeSettings(hands: .right)]
        try PracticeSettingsFile(url: store.settingsURL(for: Profiles.defaultId)).save(settings)
        try PracticeSettingsFile(url: store.settingsURL(for: mia.id)).save(settings)

        _ = try store.delete(id: mia.id)
        #expect(!FileManager.default.fileExists(atPath: store.settingsURL(for: mia.id).path))
        #expect(try PracticeSettingsFile(url: store.settingsURL(for: Profiles.defaultId)).load() == settings)

        // One left behind by a failed removal goes at the next load; listed profiles keep theirs.
        try PracticeSettingsFile(url: store.settingsURL(for: "gone1")).save(settings)
        _ = try store.load()
        #expect(!FileManager.default.fileExists(atPath: store.settingsURL(for: "gone1").path))
        #expect(try PracticeSettingsFile(url: store.settingsURL(for: Profiles.defaultId)).load() == settings)
    }
}
