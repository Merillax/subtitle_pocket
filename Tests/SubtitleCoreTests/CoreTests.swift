import XCTest
@testable import SubtitleCore
final class CoreTests: XCTestCase {
    func testDuplicatesAndWhitespace() {
        var detector = CueDetector()
        XCTAssertEqual(detector.ingest("I  don't\nknow.")?.text, "I don't know.")
        XCTAssertNil(detector.ingest("I DON’T know."))
        XCTAssertNotNil(detector.ingest("Really?"))
        XCTAssertNotNil(detector.ingest("I don't know."))
    }
    func testBlankFrames() {
        var detector = CueDetector(blankThreshold: 2)
        XCTAssertNotNil(detector.ingest("Hello")); XCTAssertNil(detector.ingest(""))
        XCTAssertNil(detector.ingest("Hello")); XCTAssertNil(detector.ingest("")); XCTAssertNil(detector.ingest(" "))
        XCTAssertNotNil(detector.ingest("Hello"))
    }
    func testResetAndSession() {
        var detector = CueDetector(); _ = detector.ingest("Hi"); detector.reset()
        XCTAssertEqual(detector.ingest("Hi", session: "Film")?.session, "Film")
    }
    func testSaveDoesNotDuplicateAndSurvivesHistoryLimit() {
        var lib = Library(); let cue = Cue(text: "Hi")
        lib.append(cue); XCTAssertTrue(lib.save(cue)); XCTAssertFalse(lib.save(cue))
        lib.append(Cue(text: "Bye"), limit: 1)
        XCTAssertEqual(lib.history.count, 1); XCTAssertEqual(lib.cards.first?.cue, cue)
    }
    func testTSV() {
        let card = Card(cue: Cue(text: "whole\nline"), expression: "get\tit", translation: "понять", notes: "note")
        XCTAssertEqual(Exporter.anki([card]), "get it\tпонять — whole line — note")
    }
    func testStorageAndCorruption() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("library.json")
        XCTAssertEqual(try LibraryStore.load(from: url), Library())
        var lib = Library(); let cue = Cue(text: "Hi"); lib.append(cue); lib.save(cue)
        try LibraryStore.save(lib, to: url); XCTAssertEqual(try LibraryStore.load(from: url), lib)
        try Data("bad".utf8).write(to: url); XCTAssertThrowsError(try LibraryStore.load(from: url))
    }
}
