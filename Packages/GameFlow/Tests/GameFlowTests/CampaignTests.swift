import ChessCore
import Foundation
import XCTest
@testable import GameFlow

final class CampaignTests: XCTestCase {
    private let order = ["cedynia-972", "niemcza-1017", "krakow-1345", "grunwald-1410", "orsza-1514", "wieden-1683"]

    func testOnlyWhiteMateInCurrentBattleAdvancesOnce() throws {
        var road = CampaignProgress()
        XCTAssertEqual(road.difficulty, .knight)
        road.record(.checkmate(winner: .black), chapterID: order[0], order: order)
        road.record(.draw(.stalemate), chapterID: order[0], order: order)
        road.record(.ongoing, chapterID: order[0], order: order)
        road.record(.checkmate(winner: .white), chapterID: order[1], order: order)
        XCTAssertTrue(road.victories.isEmpty)
        for id in order {
            road.record(.checkmate(winner: .white), chapterID: id, order: order)
            road.record(.checkmate(winner: .white), chapterID: id, order: order)
            road.record(.checkmate(winner: .black), chapterID: id, order: order)
            road.difficulty = .king
            road = try XCTUnwrap(CampaignProgress.restore(JSONEncoder().encode(road), order: order))
            XCTAssertEqual(road.difficulty, .king)
            XCTAssertEqual(road.victories.last, id)
        }
        XCTAssertEqual(road.victories, order)
    }

    func testDamagedDataAndGapsDoNotUnlockBattles() {
        for json in ["", "broken", #"{"difficulty":"king","victories":["wieden-1683"]}"#,
                     #"{"difficulty":"bad","victories":[]}"#,
                     #"{"difficulty":"knight","victories":["cedynia-972","cedynia-972"]}"#] {
            XCTAssertNil(CampaignProgress.restore(Data(json.utf8), order: order))
        }
    }

    @MainActor
    func testResumedMateKeepsOriginalLevelAndSavesWinBeforeAnimation() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = SessionStore(directory: directory)
        defer { try? FileManager.default.removeItem(at: directory) }
        var road = CampaignProgress()
        let ids = order
        let info = SessionInfo(id: UUID(), chapterID: ids[0], campaign: road.difficulty)
        let game = try Game(pgn: "1. e4 e5 2. Bc4 Nc6 3. Qh5 Nf6 *")
        try store.save(game, info: info)
        road.difficulty = .king
        let saved = try XCTUnwrap(store.read(.campaign).match)
        XCTAssertEqual(saved.info.campaignDifficulty, .knight)
        let model = GameViewModel(human: saved.info.human, opponent: StubMoveSource([]), restoring: saved.game)
        XCTAssertFalse(model.clock.enabled)
        model.onCommit = { next in
            try store.save(next, info: saved.info)
            road.record(next.status, chapterID: saved.info.chapterID, order: ids)
        }
        model.onMoveApplied = { _, _ in
            XCTAssertNil(store.read(.campaign).match)
            XCTAssertEqual(road.victories, ["cedynia-972"])
        }
        await model.tap(Square("h5")!)
        await model.tap(Square("f7")!)
        XCTAssertEqual(model.game.status, .checkmate(winner: .white))
        XCTAssertEqual(road.difficulty, .king)
        XCTAssertEqual(road.victories, ["cedynia-972"])
    }

    @MainActor
    func testLegacySlotsSurviveCampaignRecoveryAndRestart() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = SessionStore(directory: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        // Real version 1 records written before the campaign mode was added.
        let solo = #"{"record":{"version":1,"info":{"white":false,"level":"level.chrobry","rotate":false,"id":"BB05729C-0A77-4BE1-9026-F44AF7138D3C","mode":"solo","chapterID":"grunwald-1410"},"moves":["e2e4"],"handoff":false,"result":"*","current":"rnbqkbnr\/pppppppp\/8\/8\/4P3\/8\/PPPP1PPP\/RNBQKBNR b KQkq e3 0 1","start":"rnbqkbnr\/pppppppp\/8\/8\/8\/8\/PPPPPPPP\/RNBQKBNR w KQkq - 0 1"},"sha256":"mkJT4L3aOOd+u+fKeJvf3LLXZuZJW6jGRzvCy2OFnjQ="}"#
        let local = #"{"sha256":"hWQ7MIiz8XReEol6wCke5DppOsBtfGr627sIDnGNbVs=","record":{"current":"rnbqkbnr\/pppppppp\/8\/8\/4P3\/8\/PPPP1PPP\/RNBQKBNR b KQkq e3 0 1","result":"*","handoff":true,"start":"rnbqkbnr\/pppppppp\/8\/8\/8\/8\/PPPPPPPP\/RNBQKBNR w KQkq - 0 1","info":{"rotate":true,"white":true,"id":"AC1D83B0-BF2F-4022-AFD4-E9DDE3D93280","mode":"local","chapterID":"orsza-1514"},"moves":["e2e4"],"version":1}}"#
        try Data(solo.utf8).write(to: directory.appendingPathComponent("solo.json"))
        try Data(local.utf8).write(to: directory.appendingPathComponent("local.json"))
        let info = SessionInfo(id: UUID(), chapterID: order[0], campaign: .squire)
        var game = Game()
        try game.play(Move(uci: "d2d4")!)
        try store.save(game, info: info)
        let restored = try XCTUnwrap(store.read(.campaign).match)
        XCTAssertEqual(restored.info.human, .white)
        XCTAssertEqual(restored.info.level, "squire")
        XCTAssertNil(restored.clock)
        XCTAssertEqual(restored.game.position.fen, game.position.fen)
        try game.play(Move(uci: "e7e5")!)
        try store.save(game, info: info)
        try Data([0]).write(to: directory.appendingPathComponent("campaign.json"))
        XCTAssertEqual(store.read(.campaign).match?.game.moves.count, 1)
        try store.resetCampaign()
        XCTAssertNil(store.read(.campaign).match)
        XCTAssertNil(store.read(.campaign).warning)
        let legacy = try XCTUnwrap(store.read(.solo).match)
        XCTAssertEqual(legacy.info.human, .black)
        XCTAssertEqual(legacy.info.level, "level.chrobry")
        XCTAssertEqual(legacy.game.moves.map(\.uci), ["e2e4"])
        XCTAssertTrue(try XCTUnwrap(store.read(.local).match).handoff)
    }
}
