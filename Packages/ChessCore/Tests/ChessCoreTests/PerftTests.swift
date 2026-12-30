import XCTest
import ChessCore

final class PerftTests: XCTestCase {
    func testPerftStart() {
        XCTAssertEqual([1, 2, 3].map { perft(.start, depth: $0) }, [20, 400, 8902])
        let started = Date()
        let nodes = perft(.start, depth: 4)
        let elapsed = Date().timeIntervalSince(started)
        XCTAssertEqual(nodes, 197281)
        print("perft(start, 4) = \(nodes), \(elapsed) s")
        #if !DEBUG
        XCTAssertLessThan(elapsed, 10)
        #endif
    }

    func testPerftKiwipete() throws {
        let p = try XCTUnwrap(Position(fen: "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1"))
        XCTAssertEqual([1, 2, 3].map { perft(p, depth: $0) }, [48, 2039, 97862])
    }

    func testPerftPos3() throws {
        let p = try XCTUnwrap(Position(fen: "8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1"))
        XCTAssertEqual([1, 2, 3, 4].map { perft(p, depth: $0) }, [14, 191, 2812, 43238])
    }

    func testPerftPos4() throws {
        let p = try XCTUnwrap(Position(fen: "r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1"))
        XCTAssertEqual([1, 2, 3].map { perft(p, depth: $0) }, [6, 264, 9467])
    }

    func testPerftPos5() throws {
        let p = try XCTUnwrap(Position(fen: "rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8"))
        XCTAssertEqual([1, 2, 3].map { perft(p, depth: $0) }, [44, 1486, 62379])
    }

    func testPerftDepthZeroAndTerminalPositions() throws {
        let mate = try XCTUnwrap(Position(fen: "8/8/8/8/8/2k5/1q6/K7 w - - 0 1"))
        XCTAssertEqual(perft(.start, depth: 0), 1)
        XCTAssertEqual(perft(mate, depth: 0), 1)
        XCTAssertEqual(perft(mate, depth: 1), 0)
        XCTAssertEqual(perft(mate, depth: 2), 0)
        let drawn = try XCTUnwrap(Position(fen: "8/8/8/8/8/8/8/K6k w - - 100 1"))
        XCTAssertEqual(perft(drawn, depth: 1), 3)
    }

    func testPublicCoordinateAndMoveInitializers() throws {
        XCTAssertEqual(Square(file: 0, rank: 0)?.algebraic, "a1")
        XCTAssertEqual(Square(file: 7, rank: 7)?.algebraic, "h8")
        XCTAssertEqual(Square(file: 4, rank: 3), Square("e4"))
        for (file, rank) in [(-1, 0), (8, 0), (0, -1), (0, 8), (Int.max, Int.min)] {
            XCTAssertNil(Square(file: file, rank: rank))
        }
        let from = try XCTUnwrap(Square(file: 4, rank: 1))
        let to = try XCTUnwrap(Square(file: 4, rank: 3))
        let move = Move(from: from, to: to)
        XCTAssertEqual(move.uci, "e2e4")
        XCTAssertNotNil(Position.start.applying(move))
    }

    func testApplyingUpdatesStateWithoutChangingOriginal() throws {
        let original = Position.start
        let white = try XCTUnwrap(original.applying(Move(uci: "e2e4")!))
        XCTAssertEqual(white.fen, "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq e3 0 1")
        let black = try XCTUnwrap(white.applying(Move(uci: "e7e5")!))
        XCTAssertEqual(black.fen, "rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq e6 0 2")
        let knight = try XCTUnwrap(black.applying(Move(uci: "g1f3")!))
        XCTAssertEqual(knight.fen, "rnbqkbnr/pppp1ppp/8/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R b KQkq - 1 2")
        XCTAssertEqual(original.fen, "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1")
    }

    func testIllegalMovesRejected() {
        for uci in ["e2e5", "e7e5", "b1b3", "a1a3", "e1g1", "e2e2", "a3a4", "e2e4q", "e2e3n"] {
            XCTAssertNil(Position.start.applying(Move(uci: uci)!), uci)
        }
    }

    func testPinnedPieceCannotExposeKing() throws {
        let p = try XCTUnwrap(Position(fen: "4r2k/8/8/8/8/8/4R3/4K3 w - - 0 1"))
        XCTAssertFalse(p.legalMoves().contains(Move(uci: "e2d2")!))
        XCTAssertNil(p.applying(Move(uci: "e2d2")!))
        XCTAssertNotNil(p.applying(Move(uci: "e2e8")!))
    }

    func testKingsCannotMoveIntoCheckOrBeCaptured() throws {
        let p = try XCTUnwrap(Position(fen: "8/8/8/8/8/4k3/8/4K3 w - - 0 1"))
        XCTAssertNil(p.applying(Move(uci: "e1e2")!))
        let attacked = try XCTUnwrap(Position(fen: "7k/8/8/8/8/8/8/K6R w - - 0 1"))
        XCTAssertNil(attacked.applying(Move(uci: "h1h8")!))
    }

    func testCastlingMovesKingAndRookForBothSides() throws {
        let cases = [
            ("w", "e1g1", "r3k2r/8/8/8/8/8/8/R4RK1 b kq - 1 1"),
            ("w", "e1c1", "r3k2r/8/8/8/8/8/8/2KR3R b kq - 1 1"),
            ("b", "e8g8", "r4rk1/8/8/8/8/8/8/R3K2R w KQ - 1 2"),
            ("b", "e8c8", "2kr3r/8/8/8/8/8/8/R3K2R w KQ - 1 2")
        ]
        for (side, uci, expected) in cases {
            let p = try XCTUnwrap(Position(fen: "r3k2r/8/8/8/8/8/8/R3K2R \(side) KQkq - 0 1"))
            XCTAssertEqual(p.applying(Move(uci: uci)!)?.fen, expected, uci)
        }
    }

    func testCastlingRequiresRightsRookAndClearUnattackedPath() throws {
        let cases = [
            ("4k3/8/8/8/8/8/8/4K2R w - - 0 1", "e1g1"),
            ("4k3/8/8/8/8/8/8/4K3 w K - 0 1", "e1g1"),
            ("4k3/8/8/8/8/8/8/4KB1R w K - 0 1", "e1g1"),
            ("4r2k/8/8/8/8/8/8/4K2R w K - 0 1", "e1g1"),
            ("5r1k/8/8/8/8/8/8/4K2R w K - 0 1", "e1g1"),
            ("6rk/8/8/8/8/8/8/4K2R w K - 0 1", "e1g1"),
            ("7k/8/8/8/8/8/7n/4K2R w K - 0 1", "e1g1"),
            ("7k/8/8/8/8/8/8/RN2K3 w Q - 0 1", "e1c1")
        ]
        for (fen, uci) in cases {
            let p = try XCTUnwrap(Position(fen: fen))
            XCTAssertNil(p.applying(Move(uci: uci)!), fen)
            XCTAssertFalse(p.legalMoves().contains(Move(uci: uci)!), fen)
        }
    }

    func testQueensideCastlingAllowsAttackedRookAndBFile() throws {
        let p = try XCTUnwrap(Position(fen: "rr5k/8/8/8/8/8/8/R3K3 w Q - 0 1"))
        XCTAssertNotNil(p.applying(Move(uci: "e1c1")!))
    }

    func testKingAndRookMovesPermanentlyRemoveCastlingRights() throws {
        let cases = [
            ("w", "a1a2", "Kkq"), ("w", "h1h2", "Qkq"),
            ("b", "a8a7", "KQk"), ("b", "h8h7", "KQq"),
            ("w", "e1e2", "kq"), ("b", "e8e7", "KQ")
        ]
        for (side, uci, rights) in cases {
            let p = try XCTUnwrap(Position(fen: "r3k2r/8/8/8/8/8/8/R3K2R \(side) KQkq - 0 1"))
            let next = try XCTUnwrap(p.applying(Move(uci: uci)!))
            XCTAssertEqual(String(next.fen.split(separator: " ")[2]), rights, uci)
        }
        var p = try XCTUnwrap(Position(fen: "4k3/8/8/8/8/8/8/4K2R w K - 0 1"))
        for uci in ["h1h2", "e8e7", "h2h1", "e7e8"] {
            p = try XCTUnwrap(p.applying(Move(uci: uci)!))
        }
        XCTAssertNil(p.applying(Move(uci: "e1g1")!))
    }

    func testCapturingCornerRookRemovesBothAffectedRightsAndResetsClock() throws {
        let p = try XCTUnwrap(Position(fen: "r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 19 1"))
        XCTAssertEqual(p.applying(Move(uci: "a1a8")!)?.fen, "R3k2r/8/8/8/8/8/8/4K2R b Kk - 0 1")
    }

    func testEnPassantRemovesCapturedPawnForBothSides() throws {
        let cases = [
            ("4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 2", "e5d6", "4k3/8/3P4/8/8/8/8/4K3 b - - 0 2"),
            ("4k3/8/8/8/3Pp3/8/8/4K3 b - d3 0 2", "e4d3", "4k3/8/8/8/8/3p4/8/4K3 w - - 0 3")
        ]
        for (fen, uci, expected) in cases {
            let p = try XCTUnwrap(Position(fen: fen))
            XCTAssertEqual(p.applying(Move(uci: uci)!)?.fen, expected)
        }
    }

    func testEnPassantCannotExposeKing() throws {
        let p = try XCTUnwrap(Position(fen: "7k/8/8/r4pPK/8/8/8/8 w - f6 0 1"))
        XCTAssertNil(p.applying(Move(uci: "g5f6")!))
        XCTAssertFalse(p.legalMoves().contains(Move(uci: "g5f6")!))
    }

    func testEnPassantExpiresAndRequiresAnOpposingPawn() throws {
        let p = try XCTUnwrap(Position(fen: "4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 2"))
        let next = try XCTUnwrap(p.applying(Move(uci: "e1f1")!))
        let returned = try XCTUnwrap(next.applying(Move(uci: "e8f8")!))
        XCTAssertNil(returned.applying(Move(uci: "e5d6")!))
        for fen in [
            "4k3/8/8/4P3/8/8/8/4K3 w - d6 0 2",
            "4k3/8/8/3PP3/8/8/8/4K3 w - d6 0 2"
        ] {
            let invalid = try XCTUnwrap(Position(fen: fen))
            XCTAssertNil(invalid.applying(Move(uci: "e5d6")!))
        }
    }

    func testPromotionMovesGenerated() throws {
        let p = try XCTUnwrap(Position(fen: "8/P7/8/8/8/8/8/k6K w - - 0 1"))
        let moves = p.legalMoves().filter { $0.from == Square("a7") }
        XCTAssertEqual(moves.count, 4)
        XCTAssertEqual(Set(moves.compactMap(\.promotion)), [.queen, .rook, .bishop, .knight])
        XCTAssertEqual(Set(moves.map(\.uci)), ["a7a8q", "a7a8r", "a7a8b", "a7a8n"])
    }

    func testPromotionAppliesChosenPieceAndRequiresValidChoice() throws {
        let p = try XCTUnwrap(Position(fen: "8/P7/8/8/8/8/8/k6K w - - 0 1"))
        let from = try XCTUnwrap(Square("a7"))
        let to = try XCTUnwrap(Square("a8"))
        for kind in [PieceKind.queen, .rook, .bishop, .knight] {
            let move = Move(from: from, to: to, promotion: kind)
            let next = try XCTUnwrap(p.applying(move))
            XCTAssertEqual(next[to], Piece(kind: kind, side: .white))
            XCTAssertNil(next[from])
        }
        for kind in [PieceKind?.none, .pawn, .king] {
            XCTAssertNil(p.applying(Move(from: from, to: to, promotion: kind)))
        }
    }

    func testBlackPromotionAndCapturePromotion() throws {
        let p = try XCTUnwrap(Position(fen: "7K/8/8/8/8/7k/p7/1R6 b - - 11 1"))
        let promotions = p.legalMoves().filter { $0.from == Square("a2") }
        XCTAssertEqual(Set(promotions.map(\.uci)), [
            "a2a1q", "a2a1r", "a2a1b", "a2a1n",
            "a2b1q", "a2b1r", "a2b1b", "a2b1n"
        ])
        XCTAssertEqual(p.applying(Move(uci: "a2b1n")!)?.fen, "7K/8/8/8/8/7k/8/1n6 w - - 0 2")
    }
}
