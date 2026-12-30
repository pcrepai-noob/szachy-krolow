import ChessCore
import XCTest
@testable import GameFlow

@MainActor
final class SessionTests: XCTestCase {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var store: SessionStore { SessionStore(directory: folder) }
    private var solo: SessionInfo {
        SessionInfo(id: UUID(), chapterID: "grunwald-1410", human: .white, level: "level.chrobry")
    }
    private func clean() { try? FileManager.default.removeItem(at: folder) }

    func testDamagedMetadataCannotChangeHuman() throws {
        defer { clean() }
        let info = solo
        try store.save(Game(), info: info)
        let file = folder.appendingPathComponent("solo.json")
        let bytes = try Data(contentsOf: file)
        let changed = String(decoding: bytes, as: UTF8.self).replacingOccurrences(of: "\"white\":true", with: "\"white\":false")
        XCTAssertNotEqual(Data(changed.utf8), bytes)
        try Data(changed.utf8).write(to: file)
        XCTAssertNil(store.read(.solo).match)
        XCTAssertNotNil(store.read(.solo).warning)
    }

    func testIndependentSlotsAndRecovery() throws {
        defer { clean() }
        var game = Game()
        let info = solo
        try store.save(game, info: info)
        let local = SessionInfo(id: UUID(), chapterID: "orsza-1514", rotate: true)
        try game.play(Move(uci: "e2e4")!)
        try store.save(game, info: info)
        try store.save(game, info: local, handoff: true)
        let table = try XCTUnwrap(store.read(.local).match)
        XCTAssertEqual(table.info, local)
        XCTAssertTrue(table.handoff)
        try store.save(table.game, info: local)
        XCTAssertFalse(try XCTUnwrap(store.read(.local).match).handoff)
        try game.play(Move(uci: "d7d5")!)
        try store.save(game, info: info)
        try Data([0,1,2]).write(to: folder.appendingPathComponent("solo.json"))
        let fallback = store.read(.solo)
        XCTAssertNotNil(fallback.warning)
        let restored = try XCTUnwrap(fallback.match)
        XCTAssertEqual(restored.info, info)
        XCTAssertEqual(restored.game.position.fen, table.game.position.fen)
        XCTAssertEqual(restored.game.position.sideToMove, .black)
        XCTAssertEqual(restored.game.pgn, table.game.pgn)
        try store.save(restored.game, info: info)
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        XCTAssertTrue(files.contains { (try? Data(contentsOf: $0)) == Data([0,1,2]) })
    }

    func testPromotionBeforeAndAfterChoice() async throws {
        defer { clean() }
        let info = solo
        let game = Game(start: Position(fen: "7k/P7/8/8/8/8/8/K7 w - - 0 1")!)
        try store.save(game, info: info)
        let vm = GameViewModel(human: .white, opponent: StubMoveSource([]), restoring: game)
        vm.onCommit = { try self.store.save($0, info: info) }
        await vm.tap(Square("a7")!)
        await vm.tap(Square("a8")!)
        XCTAssertNotNil(vm.pendingPromotion)
        XCTAssertEqual(store.read(.solo).match?.game.position.fen, game.position.fen)
        await vm.choosePromotion(.rook)
        let saved = try XCTUnwrap(store.read(.solo).match)
        XCTAssertEqual(saved.game.position[Square("a8")!]?.kind, .rook)
        XCTAssertEqual(saved.game.moves.map(\.uci), ["a7a8r"])
    }

    func testSaveBeforeAnimationAndOnlyOneReplyAfterRestart() async throws {
        defer { clean() }
        let info = solo
        let old = GameViewModel(human: .white, opponent: StubMoveSource(["e7e5"]))
        old.onCommit = { try self.store.save($0, info: info) }
        old.onMoveApplied = { [weak old] _, _ in
            XCTAssertEqual(self.store.read(.solo).match?.game.moves.count, 1)
            old?.close()
        }
        await old.tap(Square("e2")!)
        await old.tap(Square("e4")!)
        let saved = try XCTUnwrap(store.read(.solo).match)
        let source = StubMoveSource(["e7e5"])
        let vm = GameViewModel(human: .white, opponent: source, restoring: saved.game)
        vm.onCommit = { try self.store.save($0, info: info) }
        var animated: [Move] = []
        vm.onMoveApplied = { move, _ in animated.append(move) }
        await vm.start()
        let game = try XCTUnwrap(store.read(.solo).match?.game)
        await GameViewModel(human: .white, opponent: source, restoring: game).start()
        XCTAssertEqual(source.calls, 1)
        XCTAssertEqual(animated.map(\.uci), ["e7e5"])
        XCTAssertEqual(game.pgn, vm.game.pgn)
        XCTAssertEqual(game.moves.map(\.uci), ["e2e4","e7e5"])
    }

    func testLateReplyAfterExitIsIgnored() async {
        let source = StubMoveSource(["e2e4"])
        let vm = GameViewModel(human: .black, opponent: source)
        source.beforeReply = { [weak vm] in vm?.close() }
        await vm.start()
        XCTAssertTrue(vm.game.moves.isEmpty)
    }

    func testResignationDoesNotResurrectPreviousPosition() throws {
        defer { clean() }
        let info = solo
        try store.save(Game(), info: info)
        let game = try Game(pgn: "1. e4 e5 0-1")
        try store.save(game, info: info)
        XCTAssertNil(store.read(.solo).match)
        XCTAssertNil(store.read(.solo).warning)
    }

    func testFinishedSessionAndRepetitionHistory() throws {
        defer { clean() }
        let info = solo
        let game = try Game(pgn: "1. e4 Nf6 2. Nf3 Ng8 3. Ng1 *")
        try store.save(game, info: info)
        var replay = try XCTUnwrap(store.read(.solo).match?.game)
        for uci in ["g8f6","g1f3","f6g8","f3g1"] { try replay.play(Move(uci: uci)!) }
        XCTAssertEqual(replay.status, .draw(.threefold))
        try store.save(replay, info: info)
        XCTAssertNil(store.read(.solo).match)
        XCTAssertNil(store.read(.solo).warning)
    }
}
