import ChessCore
import XCTest
@testable import GameFlow

@MainActor
final class ConfirmedBoardTests: XCTestCase {
    func testDuringLoadAndHandoff() async throws {
        var g = Game()
        let m = ConfirmedBoard(game: g, human: .white)
        try g.play(XCTUnwrap(Move(uci: "e2e4")))
        m.receive(g, human: .black, selected: nil, preview: nil, playable: false, handoff: true)
        XCTAssertTrue(m.game.moves.isEmpty)
        XCTAssertTrue(m.isInputLocked)
        var played: [String] = []
        m.onMoveApplied = { move, before in
            played.append(move.uci)
            XCTAssertEqual(before.sideToMove, .white)
        }
        m.enable()
        while m.animating { await Task.yield() }
        XCTAssertEqual(m.game.position.fen, g.position.fen)
        XCTAssertEqual(m.human, .white)
        m.receive(g, human: .black, selected: Square("e7"), preview: nil, playable: true, handoff: false)
        XCTAssertEqual(m.human, .black)
        XCTAssertEqual(m.targets, [Square("e5")!, Square("e6")!])
        XCTAssertFalse(m.isInputLocked)
        XCTAssertEqual(played, ["e2e4"])
    }

    func testReplayAndChangedHistory() async throws {
        var g = Game()
        let m = ConfirmedBoard(game: g, human: .white)
        m.enable()
        var played: [String] = []
        m.onMoveApplied = { move, _ in played.append(move.uci); await Task.yield() }
        for uci in ["e2e4","e7e5","g1f3","b8c6"] {
            try g.play(XCTUnwrap(Move(uci: uci)))
            m.receive(g, human: .white, selected: nil, preview: nil, playable: true, handoff: false)
            await Task.yield()
        }
        while m.animating { await Task.yield() }
        XCTAssertEqual(played, g.moves.map(\.uci))
        XCTAssertEqual(m.game.position.fen, g.position.fen)
        m.receive(Game(), human: .white, selected: nil, preview: nil, playable: true, handoff: false)
        XCTAssertTrue(m.failed)
        XCTAssertTrue(m.isInputLocked)
    }

    func testReadOnlyPreview() async throws {
        let g = Game()
        let m = ConfirmedBoard(game: g, human: .black)
        let hints = try XCTUnwrap(OpponentPreview(game: g, inspecting: Square("b8")!, enabled: true))
        m.enable()
        m.receive(g, human: .black, selected: nil, preview: hints, playable: true, handoff: false)
        XCTAssertEqual(m.opponentPreview, hints)
        m.receive(g, human: .black, selected: nil, preview: hints, playable: false, handoff: false)
        XCTAssertNil(m.opponentPreview)
        XCTAssertTrue(m.game.moves.isEmpty)
    }
}
