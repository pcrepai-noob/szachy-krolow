import XCTest
import DuelKit

final class TurnLimitTests: XCTestCase {
    func testTurnLimitRoundTripAndCannotChangeMidgame() throws {
        for days in [nil, 1, 3, 7] {
            let game = try Duel(matchID: "m", chapterID: "c", whiteIndex: 1, turnDays: days)
            let data = try game.encode(limit: 1000)
            let restored = try Duel.restore(data, matchID: "m", chapters: ["c"], limit: 1000)
            XCTAssertEqual(restored.turnDays, days)
            let other = try Duel(matchID: "m", chapterID: "c", whiteIndex: 1, turnDays: days == nil ? 3 : nil)
            XCTAssertThrowsError(try Duel.restore(data, matchID: "m", chapters: ["c"], limit: 1000, previous: other))
        }
        XCTAssertThrowsError(try Duel(matchID: "m", chapterID: "c", whiteIndex: 1, turnDays: -1))
    }
}
