import ChessCore
import XCTest
@testable import StockfishKit

@MainActor
final class HistoryTests: XCTestCase {
    func testHistoryAndSessionBoundaries() async throws {
        var line = Game(start: Position(fen: "7k/8/8/8/8/8/8/KR6 b - - 7 12")!)
        try line.play(Move(uci: "h8g8")!)
        try line.play(Move(uci: "b1b2")!)
        let id = UUID()
        var history = SearchHistory()
        XCTAssertTrue(history.begin(id))
        XCTAssertEqual(SearchHistory.position(line), "position fen 7k/8/8/8/8/8/8/KR6 b - - 7 12 moves h8g8 b1b2")
        XCTAssertFalse(history.begin(id))
        XCTAssertTrue(history.begin(UUID()))
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["SF_NETS_DIR"] ??
            URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../Assets-private/nets").standardizedFileURL.path)
        let engine = Engine(netsDirectory: URL(fileURLWithPath: path))
        let source = EngineMoveSource(engine: engine, level: EngineLevel.all[0], sessionID: id)
        let move = try await source.move(for: line)
        XCTAssertTrue(line.position.legalMoves().contains(move))
    }

    func testDamagedNetworkRejectedBeforeStartingEngine() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("nn-1a298aa575a0.nnue")
        try Data("damaged".utf8).write(to: url)
        do {
            try await Engine(netsDirectory: dir).start()
            XCTFail("The network was accepted")
        } catch EngineError.missingNetwork(let invalid) {
            XCTAssertEqual(invalid.path, url.path)
        }
    }
}
