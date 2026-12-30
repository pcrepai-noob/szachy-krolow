import ChessCore
import XCTest
@testable import GameFlow

@MainActor
final class GrunwaldTrialTests: XCTestCase {
    // Independent expectations from Kontrola/pozycje.json, including the halfmove clock.
    func testJump() async throws {
        try await check("skok", opening: "2kr1b1r/pp1n1ppp/2p1pn2/q7/2BP2b1/2N2N2/PPPBQPPP/2KR3R w - - 0 10",
                        moves: ["c3d5"], san: ["Nd5"], captures: [],
                        final: "2kr1b1r/pp1n1ppp/2p1pn2/q2N4/2BP2b1/5N2/PPPBQPPP/2KR3R b - - 1 10")
    }

    func testShieldBearer() async throws {
        try await check("tarczownik", opening: "1nr2rk1/pb3ppp/1p6/3p4/8/3R4/PPQ2PPP/4R1K1 w - - 0 21",
                        moves: ["d3d5"], san: ["Rxd5"], captures: ["d5"],
                        final: "1nr2rk1/pb3ppp/1p6/3R4/8/8/PPQ2PPP/4R1K1 b - - 0 21")
    }

    func testTwoCaptures() async throws {
        try await check("dwa-bicia", opening: Position.start.fen,
                        moves: ["e2e4", "d7d5", "e4d5", "d8d5"], san: ["e4", "d5", "exd5", "Qxd5"],
                        captures: ["d5", "d5"], final: "rnb1kbnr/ppp1pppp/8/3q4/8/8/PPPP1PPP/RNBQKBNR w KQkq - 0 3")
    }

    func testMateAnimatesOnlyFinalMoveAfterImport() async throws {
        try await check("mat", opening: "rnbqkbnr/pppp1ppp/8/4p3/6P1/5P2/PPPPP2P/RNBQKBNR b KQkq g3 0 2",
                        moves: ["d8h4"], san: ["Qh4#"], captures: [],
                        final: "rnb1kbnr/pppp1ppp/8/4p3/6Pq/5P2/PPPPP2P/RNBQKBNR w KQkq - 1 3")
    }

    private func check(_ argument: String, opening: String, moves: [String], san: [String],
                       captures: [String], final: String) async throws {
        let trial = try XCTUnwrap(GrunwaldTrial(arguments: ["app", "-grunwaldProba", argument]))
        for side in [Side.white, .black] {
            let board = trial.makeBoard(human: side)
            XCTAssertEqual(board.game.position.fen, opening)
            var animated: [String] = [], notation: [String] = [], taken: [String] = []
            board.onMoveApplied = { move, before in
                animated.append(move.uci)
                notation.append(before.san(move))
                if let plan = CapturePlan.make(move: move, before: before, fast: false) {
                    taken.append(plan.capturedSquare.algebraic)
                }
                await Task.yield()
            }
            board.enable()
            let timings = try await trial.play(on: board)
            XCTAssertEqual(animated, moves)
            XCTAssertEqual(notation, san)
            XCTAssertEqual(taken, captures)
            XCTAssertEqual(timings.count, captures.count)
            XCTAssertEqual(board.human, side)
            XCTAssertFalse(board.animating)
            XCTAssertFalse(board.failed)
            XCTAssertEqual(board.game.position.fen, final)
            if argument == "mat" {
                XCTAssertEqual(board.game.moves.map(\.uci), ["f2f3", "e7e5", "g2g4", "d8h4"])
                XCTAssertEqual(board.game.status, .checkmate(winner: .black))
                XCTAssertEqual(board.game.pgn, "[Result \"0-1\"]\n\n1. f3 e5 2. g4 Qh4# 0-1")
            } else {
                XCTAssertEqual(board.game.status, .ongoing)
            }
        }
    }

    func testIncompleteOrUnknownArgumentDoesNotStartTrial() {
        XCTAssertNil(GrunwaldTrial(arguments: ["app", "-autostart"]))
        XCTAssertNil(GrunwaldTrial(arguments: ["app", "-grunwaldProba"]))
        XCTAssertNil(GrunwaldTrial(arguments: ["app", "-grunwaldProba", "unknown"]))
    }

    func testRepeatAndSwitchDuringFirstCaptureCancelOldAnimation() async throws {
        for next in [GrunwaldTrial.twoCaptures, .jump] {
            let old = GrunwaldTrial.twoCaptures.makeBoard(human: .white)
            var played: [String] = []
            let (contacts, signal) = AsyncStream<CheckedContinuation<Void, Never>>.makeStream()
            old.onMoveApplied = { move, _ in
                played.append(move.uci)
                if move.uci == "e4d5" {
                    await withCheckedContinuation { signal.yield($0) }
                    XCTAssertTrue(Task.isCancelled)
                }
            }
            old.enable()
            let running = Task {
                defer { signal.finish() }
                return try await GrunwaldTrial.twoCaptures.play(on: old)
            }
            var iterator = contacts.makeAsyncIterator()
            guard let contact = await iterator.next() else { return XCTFail("No first capture") }
            XCTAssertTrue(old.animating)
            old.stop()
            let fresh = next.makeBoard(human: .black)
            XCTAssertFalse(fresh === old)
            XCTAssertTrue(fresh.game.moves.isEmpty)
            XCTAssertFalse(fresh.animating)
            XCTAssertNil(fresh.onMoveApplied)
            fresh.enable()
            // Let the old callback return only after the new run has finished.
            do {
                defer { contact.resume() }
                _ = try await next.play(on: fresh)
            }
            do {
                _ = try await running.value
                XCTFail("Cancelled trial reported completion")
            } catch is CancellationError {}
            XCTAssertEqual(fresh.game.moves.map(\.uci), next == .jump ? ["c3d5"] : ["e2e4", "d7d5", "e4d5", "d8d5"])
            XCTAssertEqual(played, ["e2e4", "d7d5", "e4d5"])
            XCTAssertNil(old.onMoveApplied)
            XCTAssertFalse(old.ready)
        }
    }
}
