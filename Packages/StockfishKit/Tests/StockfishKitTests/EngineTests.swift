import ChessCore
import Foundation
import XCTest
@testable import StockfishKit

@MainActor
final class EngineTests: XCTestCase {
    private static let netsDirectory: URL = {
        if let path = ProcessInfo.processInfo.environment["SF_NETS_DIR"] {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("../../../../Assets-private/nets", isDirectory: true)
            .standardizedFileURL
    }()
    private static let engine = Engine(netsDirectory: netsDirectory)
    private let mateFEN = "6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1"

    func testAStopDuringStartupDoesNotStartLater() async throws {
        let search = Task {
            try await Self.engine.bestMove(fen: Position.start.fen, level: .full)
        }
        try await Task.sleep(for: .milliseconds(10))
        await Self.engine.stop()
        do {
            _ = try await search.value
            XCTFail("stop() must also cancel a search waiting for UCI initialization")
        } catch is CancellationError {}

        let move = try await Self.engine.bestMove(fen: mateFEN, level: .full)
        XCTAssertEqual(move.uci, "d1d8")
    }

    func testFindsMateInOne() async throws {
        let move = try await Self.engine.bestMove(fen: mateFEN, level: .full)
        XCTAssertEqual(move.uci, "d1d8")
    }

    func testReturnsLegalMoveFromStart() async throws {
        let move = try await Self.engine.bestMove(fen: Position.start.fen, level: EngineLevel.all[0])
        XCTAssertTrue(Position.start.legalMoves().contains(move), move.uci)
    }

    func testEvaluateMate() async throws {
        let evaluation = try await Self.engine.evaluate(fen: mateFEN, depth: 10)
        XCTAssertEqual(evaluation.mateIn, 1)
        XCTAssertNil(evaluation.centipawns)
        XCTAssertEqual(evaluation.pv.first?.uci, "d1d8")
    }

    func testSquireFollowedByQuickGameAndEvaluation() async throws {
        let level = EngineLevel.squire(battle: 4)
        let weak = try await Self.engine.bestMove(fen: Position.start.fen, level: level)
        XCTAssertTrue(Position.start.legalMoves().contains(weak))
        let ordinary = try await Self.engine.bestMove(fen: Position.start.fen, level: .all[0])
        XCTAssertTrue(Position.start.legalMoves().contains(ordinary))
        _ = try await Self.engine.bestMove(fen: Position.start.fen, level: level)
        let analysis = try await Self.engine.evaluate(fen: mateFEN, depth: 10)
        XCTAssertEqual(analysis.mateIn, 1)
        XCTAssertEqual(analysis.pv.first?.uci, "d1d8")
    }

    func testCancellingSwiftTaskThenNewSearchReturnsMove() async throws {
        try await Self.engine.start()
        let search = Task {
            try await Self.engine.bestMove(
                fen: Position.start.fen,
                level: EngineLevel(nameKey: "level.sobieski", elo: nil, moveTimeMs: 10_000)
            )
        }
        try await Task.sleep(for: .milliseconds(100))
        search.cancel()
        do {
            _ = try await search.value
            XCTFail("Swift task cancellation must stop the native search")
        } catch is CancellationError {}

        let move = try await Self.engine.bestMove(fen: mateFEN, level: .full)
        XCTAssertEqual(move.uci, "d1d8")
    }

    func testMoveSourceUsesCurrentGamePosition() async throws {
        var game = Game()
        try game.play(Move(uci: "e2e4")!)
        let source: any MoveSource = EngineMoveSource(engine: Self.engine, level: EngineLevel.all[0])
        let move = try await source.move(for: game)
        XCTAssertTrue(game.position.legalMoves().contains(move), move.uci)
    }

    func testStopThenNewSearchReturnsMove() async throws {
        try await Self.engine.start()
        let longSearch = Task {
            try await Self.engine.bestMove(
                fen: Position.start.fen,
                level: EngineLevel(nameKey: "level.sobieski", elo: nil, moveTimeMs: 10_000)
            )
        }
        try await Task.sleep(for: .milliseconds(100))
        let clock = ContinuousClock()
        let stopStarted = clock.now
        await Self.engine.stop()
        XCTAssertLessThan(stopStarted.duration(to: clock.now), .seconds(3))
        do {
            _ = try await longSearch.value
            XCTFail("Stopped search should be cancelled")
        } catch is CancellationError {
            // stop() must drain this search before another go command.
        }

        let mate = try await Self.engine.bestMove(fen: mateFEN, level: .full)
        XCTAssertEqual(mate.uci, "d1d8", "No stale bestmove from the stopped start position")
        let move = try await Self.engine.bestMove(fen: Position.start.fen, level: EngineLevel.all[0])
        XCTAssertTrue(Position.start.legalMoves().contains(move), move.uci)
    }
}
