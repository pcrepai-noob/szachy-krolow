import ChronicleKit
import XCTest

final class LocalizedChronicleTests: XCTestCase {
    func testLanguageSwitchChangesProseAndKeepsProgressAndPuzzles() throws {
        let pl = try Chronicle.polish()
        for locale in ["en", "nl", "de"] {
            let other = pl.localized(locale) { locale + " " + $0 }
            try other.validate()
            XCTAssertEqual(other.locale, locale)
            XCTAssertEqual(pl.paths.map(\.cards), other.paths.map(\.cards))
            for chapter in pl.chapters {
                let item = try XCTUnwrap(other.chapter(chapter.id))
                XCTAssertNotEqual(item.prologue, chapter.prologue)
                XCTAssertNotEqual(item.white.name, chapter.white.name)
                XCTAssertEqual(item.themes3D, chapter.themes3D)
                XCTAssertEqual(item.puzzle.fen, chapter.puzzle.fen)
                XCTAssertEqual(item.puzzle.lines, chapter.puzzle.lines)
                XCTAssertEqual(item.cards.map(\.id), chapter.cards.map(\.id))
                XCTAssertEqual(item.cards.map(\.refs), chapter.cards.map(\.refs))
            }
        }
    }
}
