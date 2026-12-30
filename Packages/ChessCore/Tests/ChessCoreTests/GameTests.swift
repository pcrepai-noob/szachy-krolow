import XCTest
import ChessCore

final class GameTests: XCTestCase {
    func testPlayingMoveUpdatesPositionAndHistory() throws {
        var game = Game()
        try game.play(Move(uci: "e2e4")!)
        XCTAssertEqual(game.moves.map(\.uci), ["e2e4"])
        XCTAssertEqual(game.position.fen, "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq e3 0 1")
        XCTAssertEqual(game.status, .ongoing)
    }

    func testIllegalMoveThrowsWithoutChangingGame() {
        var game = Game()
        let move = Move(uci: "e2e5")!
        XCTAssertThrowsError(try game.play(move)) { error in
            XCTAssertEqual((error as? IllegalMove)?.move, move)
        }
        XCTAssertTrue(game.moves.isEmpty)
        XCTAssertEqual(game.position.fen, Position.start.fen)
        XCTAssertEqual(game.status, .ongoing)
    }

    func testGameCopiesKeepIndependentHistory() throws {
        var original = Game()
        try original.play(Move(uci: "g1f3")!)
        var copy = original
        try copy.play(Move(uci: "g8f6")!)
        XCTAssertEqual(original.moves.map(\.uci), ["g1f3"])
        XCTAssertEqual(original.position.sideToMove, .black)
        XCTAssertEqual(copy.moves.map(\.uci), ["g1f3", "g8f6"])
        XCTAssertEqual(copy.position.sideToMove, .white)
    }

    func testGamePreservesPositionalDraws() throws {
        let cases: [(String, GameStatus)] = [
            ("7k/5Q2/6K1/8/8/8/8/8 b - - 0 1", .draw(.stalemate)),
            ("8/8/8/8/8/8/8/K6k w - - 0 1", .draw(.insufficientMaterial)),
            ("7k/8/8/8/8/8/8/KR6 w - - 100 51", .draw(.fiftyMove))
        ]
        for (fen, status) in cases {
            let position = try XCTUnwrap(Position(fen: fen))
            XCTAssertEqual(Game(start: position).status, status, fen)
        }
    }

    func testThreefoldCountsInitialPositionAndIgnoresClocks() throws {
        var game = Game()
        let cycle = ["g1f3", "g8f6", "f3g1", "f6g8"]
        for uci in cycle { try game.play(Move(uci: uci)!) }
        XCTAssertEqual(game.status, .ongoing)
        for uci in cycle { try game.play(Move(uci: uci)!) }
        XCTAssertEqual(game.position.fen, "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 8 5")
        XCTAssertEqual(game.status, .draw(.threefold))
    }

    func testRepetitionKeyIncludesCastlingRights() throws {
        let position = try XCTUnwrap(Position(fen: "r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1"))
        var game = Game(start: position)
        let cycle = ["e1f1", "e8f8", "f1e1", "f8e8"]
        for _ in 0..<2 {
            for uci in cycle { try game.play(Move(uci: uci)!) }
        }
        XCTAssertEqual(game.status, .ongoing)
        // The intermediate position repeats before a third full cycle can finish.
        for uci in cycle.prefix(2) { try game.play(Move(uci: uci)!) }
        XCTAssertEqual(game.status, .draw(.threefold))
        XCTAssertThrowsError(try game.play(Move(uci: cycle[2])!))
    }

    func testRepetitionKeyIncludesEnPassantTarget() throws {
        let position = try XCTUnwrap(Position(fen: "6nk/8/8/3pP3/8/8/8/KN6 w - d6 0 1"))
        var game = Game(start: position)
        let cycle = ["b1c3", "g8f6", "c3b1", "f6g8"]
        for _ in 0..<2 {
            for uci in cycle { try game.play(Move(uci: uci)!) }
        }
        XCTAssertEqual(game.status, .ongoing)
        // The intermediate position repeats before a third full cycle can finish.
        for uci in cycle.prefix(1) { try game.play(Move(uci: uci)!) }
        XCTAssertEqual(game.status, .draw(.threefold))
        XCTAssertThrowsError(try game.play(Move(uci: cycle[1])!))
    }

    func testSANKnightMove() {
        let move = Move(uci: "g1f3")!
        XCTAssertEqual(Position.start.san(move), "Nf3")
        XCTAssertEqual(Position.start.move(san: "Nf3"), move)
    }

    func testSANCastlingBothSidesAndWings() throws {
        for side in ["w", "b"] {
            let position = try XCTUnwrap(Position(fen: "r3k2r/8/8/8/8/8/8/R3K2R \(side) KQkq - 0 1"))
            let rank = side == "w" ? "1" : "8"
            for (file, san) in [("g", "O-O"), ("c", "O-O-O")] {
                let move = Move(uci: "e\(rank)\(file)\(rank)")!
                XCTAssertEqual(position.san(move), san)
                XCTAssertEqual(position.move(san: san), move)
            }
        }
    }

    func testSANPawnCapture() throws {
        let position = try XCTUnwrap(Position(fen: "rnbqkbnr/ppp1pppp/8/3p4/4P3/8/PPPP1PPP/RNBQKBNR w KQkq d6 0 2"))
        XCTAssertEqual(position.san(Move(uci: "e4d5")!), "exd5")
        XCTAssertEqual(position.move(san: "exd5")?.uci, "e4d5")
    }

    func testSANEnPassantCapture() throws {
        let position = try XCTUnwrap(Position(fen: "7k/8/8/3pP3/8/8/8/K7 w - d6 0 1"))
        XCTAssertEqual(position.san(Move(uci: "e5d6")!), "exd6")
        XCTAssertEqual(position.move(san: "exd6")?.uci, "e5d6")
    }

    func testSANPromotionWithCheck() throws {
        let position = try XCTUnwrap(Position(fen: "k7/4P3/8/8/8/8/8/7K w - - 0 1"))
        XCTAssertEqual(position.san(Move(uci: "e7e8q")!), "e8=Q+")
        XCTAssertEqual(position.move(san: "e8=Q+")?.uci, "e7e8q")
    }

    func testSANUnderpromotionAndCapturePromotion() throws {
        let position = try XCTUnwrap(Position(fen: "k4r2/4P3/8/8/8/8/8/7K w - - 0 1"))
        for (uci, san) in [("e7e8r", "e8=R+"), ("e7e8b", "e8=B"), ("e7f8n", "exf8=N")] {
            XCTAssertEqual(position.san(Move(uci: uci)!), san)
            XCTAssertEqual(position.move(san: san)?.uci, uci)
        }
    }

    func testSANFileDisambiguation() throws {
        let position = try XCTUnwrap(Position(fen: "1n2kn2/8/8/8/8/8/8/K7 b - - 0 1"))
        XCTAssertEqual(position.san(Move(uci: "b8d7")!), "Nbd7")
        XCTAssertEqual(position.san(Move(uci: "f8d7")!), "Nfd7")
        XCTAssertEqual(position.move(san: "Nbd7")?.uci, "b8d7")
        XCTAssertNil(position.move(san: "Nd7"))
    }

    func testSANRankDisambiguation() throws {
        let position = try XCTUnwrap(Position(fen: "7k/8/8/8/8/R7/8/R6K w - - 0 1"))
        for (uci, san) in [("a1a2", "R1a2"), ("a3a2", "R3a2")] {
            XCTAssertEqual(position.san(Move(uci: uci)!), san)
            XCTAssertEqual(position.move(san: san)?.uci, uci)
        }
    }

    func testSANFileAndRankDisambiguation() throws {
        let position = try XCTUnwrap(Position(fen: "7k/8/8/8/8/1N6/8/1N3N1K w - - 0 1"))
        for (uci, san) in [("b1d2", "Nb1d2"), ("b3d2", "N3d2"), ("f1d2", "Nfd2")] {
            XCTAssertEqual(position.san(Move(uci: uci)!), san)
            XCTAssertEqual(position.move(san: san)?.uci, uci)
        }
    }

    func testSANIgnoresPinnedAlternative() throws {
        let position = try XCTUnwrap(Position(fen: "4r2k/8/8/8/8/8/4N1N1/4K3 w - - 0 1"))
        XCTAssertEqual(position.san(Move(uci: "g2f4")!), "Nf4")
        XCTAssertEqual(position.move(san: "Nf4")?.uci, "g2f4")
    }

    func testSANCheckmateSuffix() throws {
        var position = Position.start
        for uci in ["f2f3", "e7e5", "g2g4"] {
            position = try XCTUnwrap(position.applying(Move(uci: uci)!))
        }
        XCTAssertEqual(position.san(Move(uci: "d8h4")!), "Qh4#")
        XCTAssertEqual(position.move(san: "Qh4#")?.uci, "d8h4")
    }

    func testSANImportAcceptsAnnotationsAndZeroCastling() throws {
        XCTAssertEqual(Position.start.move(san: "Nf3!?")?.uci, "g1f3")
        let position = try XCTUnwrap(Position(fen: "r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1"))
        XCTAssertEqual(position.move(san: "0-0")?.uci, "e1g1")
        XCTAssertEqual(position.move(san: "0-0-0")?.uci, "e1c1")
    }

    func testSANRejectsIllegalOrMalformedMoves() {
        for san in ["", "e5", "Nf6", "e2e4", "O-O", "Qz9"] {
            XCTAssertNil(Position.start.move(san: san), san)
        }
        XCTAssertEqual(Position.start.san(Move(uci: "e2e5")!), "")
    }
}
