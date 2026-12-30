import ChessCore
import XCTest
@testable import GameFlow

/// The repeatable trials listed in POSTEP.md, run through the same view model as the game.
@MainActor
final class RepeatableTrialTests: XCTestCase {
    private func sq(_ name: String) -> Square { Square(name)! }

    func testKnightPreviewFromStartLeavesGameUntouched() async {
        let vm = GameViewModel(human: .white, opponent: StubMoveSource([]))
        let pgn = vm.game.pgn
        await vm.tap(sq("g8"), previewOpponent: true)
        XCTAssertEqual(vm.opponentPreview?.targets, [sq("f6"), sq("h6")])
        XCTAssertEqual(vm.opponentPreview?.captures, [])
        await vm.tap(sq("g8"), previewOpponent: true)
        XCTAssertNil(vm.opponentPreview)
        XCTAssertEqual(vm.game.pgn, pgn)
        XCTAssertEqual(vm.game.position.fen, Position.start.fen)
        XCTAssertTrue(vm.game.position.sideToMove == Side.white)
    }

    func testAllFourPromotionsFromTrialPosition() async {
        let expected: [PieceKind: String] = [.queen: "q", .rook: "r", .bishop: "b", .knight: "n"]
        for (kind, suffix) in expected {
            let vm = GameViewModel(human: .white, opponent: StubMoveSource(["h8g7"]),
                                   start: Position(fen: "7k/P7/8/8/8/8/8/K7 w - - 0 1")!)
            await vm.tap(sq("a7"))
            await vm.tap(sq("a8"))
            XCTAssertNotNil(vm.pendingPromotion)
            await vm.choosePromotion(kind)
            XCTAssertEqual(vm.game.moves.first?.uci, "a7a8" + suffix)
            XCTAssertEqual(vm.game.position[sq("a8")], Piece(kind: kind, side: .white))
            XCTAssertFalse(vm.isInputLocked)
        }
    }

    func testFoolsMateAndCastlingTrials() throws {
        var mate = Game()
        for uci in ["f2f3", "e7e5", "g2g4", "d8h4"] { try mate.play(Move(uci: uci)!) }
        XCTAssertEqual(mate.status, .checkmate(winner: .black))
        var castle = Game()
        for uci in ["e2e4", "e7e5", "g1f3", "b8c6", "f1c4", "g8f6", "e1g1"] { try castle.play(Move(uci: uci)!) }
        XCTAssertEqual(castle.position[sq("g1")], Piece(kind: .king, side: .white))
        XCTAssertEqual(castle.position[sq("f1")], Piece(kind: .rook, side: .white))
        var passant = Game()
        for uci in ["e2e4", "a7a6", "e4e5", "d7d5", "e5d6"] { try passant.play(Move(uci: uci)!) }
        XCTAssertNil(passant.position[sq("d5")])
        XCTAssertEqual(passant.position[sq("d6")], Piece(kind: .pawn, side: .white))
    }
}
