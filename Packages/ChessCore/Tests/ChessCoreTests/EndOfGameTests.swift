import XCTest
@testable import ChessCore

final class EndOfGameTests: XCTestCase {
    func testE4CountsEvenWithoutCapturerAndAfterReload() throws {
        var game = Game()
        try game.play(Move(uci: "e2e4")!)
        let first = game.position
        XCTAssertTrue(first.fen.contains(" e3 "))
        for cycle in 1...2 {
            for uci in ["g8f6", "g1f3", "f6g8", "f3g1"] { try game.play(Move(uci: uci)!) }
            XCTAssertEqual(first.repetitionKey, game.position.repetitionKey)
            XCTAssertEqual(Set(first.legalMoves()), Set(game.position.legalMoves()))
            if cycle == 1 { game = try Game(pgn: game.pgn) }
        }
        XCTAssertEqual(game.status, .draw(.threefold))
        XCTAssertTrue(game.pgn.hasSuffix("1/2-1/2"))
        XCTAssertEqual(try Game(pgn: game.pgn).pgn, game.pgn)
    }

    func testNoMoveAfterDrawOrResignation() throws {
        var game = try Game(pgn: "1. Nf3 Nf6 2. Ng1 Ng8 3. Nf3 Nf6 4. Ng1 Ng8 *")
        let pgn = game.pgn
        XCTAssertThrowsError(try game.play(Move(uci: "e2e4")!))
        XCTAssertEqual(game.pgn, pgn)
        for marker in ["1-0","0-1","1/2-1/2"] {
            var ended = try Game(pgn: "[Result \"\(marker)\"]\n\n1. e4 \(marker)")
            XCTAssertThrowsError(try ended.play(Move(uci: "e7e5")!))
            XCTAssertEqual(try Game(pgn: ended.pgn).pgn, ended.pgn)
            XCTAssertTrue(ended.pgn.hasSuffix("e4 \(marker)"))
        }
    }

    func testImportedAsteriskDoesNotOverrideMate() throws {
        var game = try Game(pgn: "1. f3 e5 2. g4 *")
        try game.play(Move(uci: "d8h4")!)
        XCTAssertTrue(game.pgn.hasSuffix("Qh4# 0-1"))
        XCTAssertEqual(game.tags["Result"], "0-1")
        XCTAssertEqual(try Game(pgn: game.pgn).pgn, game.pgn)
    }

    func testOnlyLegalEnPassantChangesRepetitionKey() throws {
        for (pieces, expected) in [("k4r2/8/8/3pP3", ["e5d6"]), ("k3r3/8/8/3pP3", []),
                                   ("k3r3/8/8/2PpP3", ["c5d6"])] {
            let fen = pieces + "/8/8/8/4K3 w - d6 0 2"
            let p = try XCTUnwrap(Position(fen: fen))
            let other = try XCTUnwrap(Position(fen: fen.replacingOccurrences(of: "d6", with: "-")))
            XCTAssertEqual(p.legalMoves().map(\.uci).filter { $0.hasSuffix("d6") }, expected)
            XCTAssertEqual(p.repetitionKey == other.repetitionKey, expected.isEmpty)
        }
    }

    func testSideAndCastlingRightsButNotClocksMatter() throws {
        let board = "r3k2r/8/8/8/8/8/8/R3K2R "
        func key(_ suffix: String) throws -> String {
            try XCTUnwrap(Position(fen: board + suffix)).repetitionKey
        }
        let first = try key("w KQkq - 0 1")
        XCTAssertEqual(first, try key("w KQkq - 14 8"))
        XCTAssertNotEqual(first, try key("b KQkq - 0 1"))
        XCTAssertNotEqual(first, try key("w Qkq - 0 1"))
    }

    func testPerftFive() { XCTAssertEqual(perft(.start, depth: 5), 4_865_609) }
}
