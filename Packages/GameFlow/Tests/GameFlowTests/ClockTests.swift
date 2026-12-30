import ChessCore
import Foundation
import XCTest
@testable import GameFlow

@MainActor
final class ClockTests: XCTestCase {
    final class Time { var value = 0.0 }
    struct Reply: MoveSource {
        func move(for game: Game) async throws -> Move { Move(uci: "e7e5")! }
    }

    func testPauseIncrementHandoffAndResume() throws {
        let t = Time()
        let clock = MatchClock(state: ClockState(TimeControl(seconds: 180, increment: 2)), now: { t.value })
        t.value = 20
        clock.start(.white)
        t.value = 27.5
        clock.pause()
        t.value = 200
        XCTAssertEqual(clock.remaining(.white), 172.5)
        clock.start(.white)
        t.value = 201.5
        try clock.commit(.white) { _ in }
        t.value += 10
        XCTAssertEqual(clock.remaining(.white), 173)
        XCTAssertEqual(clock.remaining(.black), 180)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = SessionStore(directory: dir)
        var g = Game()
        try g.play(Move(uci: "e2e4")!)
        try store.save(g, info: SessionInfo(id: UUID(), chapterID: "cedynia-972", rotate: true),
                       handoff: true, clock: clock.state)
        let saved = try XCTUnwrap(store.read(.local).match)
        XCTAssertEqual(saved.clock, clock.state)
        XCTAssertTrue(saved.handoff)
    }

    func testMoveLimitResetsOnlyAfterCommitAndExpiredMoveCannotBeSaved() throws {
        let t = Time()
        let clock = MatchClock(state: ClockState(TimeControl(moveLimit: 15)), now: { t.value })
        clock.start(.white)
        t.value = 9
        XCTAssertThrowsError(try clock.commit(.white) { _ in throw CocoaError(.fileWriteUnknown) })
        XCTAssertEqual(clock.remaining(.white), 6)
        try clock.commit(.white) { _ in }
        XCTAssertEqual(clock.remaining(.white), 15)
        clock.start(.black)
        t.value = 24
        XCTAssertThrowsError(try clock.commit(.black) { _ in XCTFail() })
        XCTAssertEqual(clock.flagged, .black)
    }

    func testBothLimitsAndBackground() async {
        let t = Time()
        let clock = MatchClock(state: ClockState(TimeControl(seconds: 45, increment: 3, moveLimit: 12)), now: { t.value })
        let vm = GameViewModel(human: .white, opponent: Reply(), restoring: Game(), clock: clock)
        await vm.start()
        t.value = 6
        vm.suspend()
        t.value = 200
        vm.resume()
        XCTAssertEqual(clock.remaining(.white), 6)
        XCTAssertEqual(clock.remaining(.black), 12)
        XCTAssertEqual(clock.bank(.white), 39)
        t.value = 207
        await vm.tap(Square("e2")!)
        XCTAssertNil(vm.selected)
        XCTAssertEqual(vm.game.resultMarker, "0-1")
        XCTAssertEqual(vm.game.tags["MoveLimit"], "12")
        XCTAssertEqual(vm.game.tags["TimeControl"], "45+3")
    }

    func testTimeoutWithTwoKnightsAgainstBareKing() throws {
        for (fen, result) in [("7k/8/8/8/8/8/8/KNN5 b - - 0 1", "1/2-1/2"),
                              ("7k/7p/8/8/8/8/8/KNN5 b - - 0 1", "1-0")] {
            let time = Time()
            let clock = MatchClock(state: ClockState(TimeControl(seconds: 60)), now: { time.value })
            clock.start(.black)
            time.value = 61
            clock.check()
            let game = Game(start: try XCTUnwrap(Position(fen: fen)))
            XCTAssertEqual(clock.annotated(game).resultMarker, result)
        }
    }

    func testLateTapPromotionAndTimeoutResult() async throws {
        let t = Time()
        let clock = MatchClock(state: ClockState(TimeControl(seconds: 60, increment: 2, moveLimit: 10)), now: { t.value })
        let pos = try XCTUnwrap(Position(fen: "7k/P7/8/8/8/8/8/7K w - - 0 1"))
        let vm = GameViewModel(human: .white, opponent: Reply(), restoring: Game(start: pos), clock: clock)
        await vm.start()
        await vm.tap(Square("a7")!)
        await vm.tap(Square("a8")!)
        XCTAssertNotNil(vm.pendingPromotion)
        t.value = 10
        await vm.choosePromotion(.queen)
        XCTAssertNil(vm.pendingPromotion)
        XCTAssertTrue(vm.game.moves.isEmpty)
        XCTAssertEqual(vm.game.resultMarker, "1/2-1/2")
        XCTAssertTrue(vm.game.pgn.contains("time forfeit"))
    }

    func testNoClockChargeDuringAnimationAndTimeoutPersists() async {
        let t = Time()
        let clock = MatchClock(state: ClockState(TimeControl(seconds: 60, increment: 1)), now: { t.value })
        let vm = GameViewModel(human: .white, opponent: Reply(), restoring: Game(), clock: clock)
        var saved = ""
        vm.onCommit = { saved = $0.resultMarker }
        vm.onMoveApplied = { _,_ in t.value += 99 }
        await vm.start()
        t.value = 5
        await vm.tap(Square("e2")!)
        await vm.tap(Square("e4")!)
        XCTAssertEqual(clock.remaining(.white), 56)
        XCTAssertEqual(clock.remaining(.black), 61)
        t.value += 57
        vm.checkTimeout()
        XCTAssertEqual(saved, "0-1")
        XCTAssertEqual(vm.game.resultMarker, "0-1")
        XCTAssertEqual(vm.game.moves.count, 2)
    }
}
