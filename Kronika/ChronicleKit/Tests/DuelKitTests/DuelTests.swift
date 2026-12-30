import ChessCore
import ChronicleKit
import DuelKit
import Foundation
import XCTest

final class DuelTests: XCTestCase {
    func testHandoffSurvivesRestartWithoutReplayingCapture() throws {
        var table = try SharedTable(chapterID: episodeID, rotate: true)
        for uci in ["e2e4", "d7d5", "e4d5", "d8d5"] {
            table.handOver()
            try table.play(Move(uci: uci)!)
        }
        let game = table.duel.game
        XCTAssertEqual(game.position.fen, "rnb1kbnr/ppp1pppp/8/3q4/8/8/PPPP1PPP/RNBQKBNR w KQkq - 0 3")
        var new = try SharedTable(restoring: game, id: table.duel.matchID, chapterID: episodeID,
                                  rotate: true, handoff: true)
        XCTAssertEqual(new.duel.pgn(event: "test"), table.duel.pgn(event: "test"))
        XCTAssertEqual(new.orientation, .white)
        XCTAssertThrowsError(try new.play(Move(uci: "g1f3")!))
        new.handOver()
        try new.play(Move(uci: "g1f3")!)
        XCTAssertEqual(new.duel.ply, 5)
    }

    let episodeID = "grunwald-1410"
    let limit = 64000

    func read(_ data: Data, previous: Duel? = nil, id: String = "m") throws -> Duel {
        try Duel.restore(data, matchID: id, chapters: [episodeID], limit: limit, previous: previous)
    }
    func make() throws -> Duel {
        try Duel(matchID: "m", chapterID: episodeID, whiteIndex: 1)
    }
    func move(_ raw: String) throws -> Move { try XCTUnwrap(Move(uci: raw)) }

    func play(_ s: String) throws -> Duel {
        var d = try make()
        for u in s.split(separator: " ") {
            let seat = try XCTUnwrap(d.nextIndex)
            d = try d.playing(move(String(u)), by: seat)
            d = try read(d.encode(limit: limit))
        }
        return d
    }

    func testSeatsAcrossAllSixChapters() throws {
        let c = try Chronicle.polish()
        for ch in c.chapters {
            for w in 0...1 {
                let d = try Duel(matchID: "m", chapterID: ch.id, whiteIndex: w)
                XCTAssertEqual(try d.side(for: w), .white)
                XCTAssertEqual(try d.side(for: 1-w), .black)
                XCTAssertTrue(d.canSend(localIndex: w, currentIndex: w, serviceEnded: false))
                let after = try d.playing(move("e2e4"), by: w)
                let peer = try Duel.restore(after.encode(limit: limit), matchID: "m", chapters: Set(c.chapters.map(\.id)), limit: limit)
                XCTAssertEqual(peer.nextIndex, 1-w)
                XCTAssertEqual(peer.chapterID, ch.id)
                XCTAssertEqual(peer.game.position.fen, after.game.position.fen)
                XCTAssertEqual(d.ply, 0)
            }
        }
    }

    func testWrongTurnAndIllegalMove() throws {
        let d = try make()
        XCTAssertThrowsError(try d.playing(move("e2e4"), by: 0))
        XCTAssertThrowsError(try d.playing(move("e2e5"), by: 1))
        XCTAssertFalse(d.canSend(localIndex: 1, currentIndex: nil, serviceEnded: false))
        XCTAssertFalse(d.canSend(localIndex: 1, currentIndex: 0, serviceEnded: false))
        XCTAssertFalse(d.canSend(localIndex: 1, currentIndex: 1, serviceEnded: true))
        XCTAssertThrowsError(try d.side(for: 2))
        XCTAssertThrowsError(try Duel(matchID: "m", chapterID: episodeID, whiteIndex: -1))
    }

    func testLocalRotatesOnlyWithHandoff() throws {
        var t = try SharedTable(chapterID: episodeID, rotate: true)
        XCTAssertEqual(t.orientation, .white)
        try t.play(move("e2e4"))
        XCTAssertTrue(t.waitingForHandoff)
        XCTAssertThrowsError(try t.play(move("e7e5")))
        t.handOver()
        XCTAssertEqual(t.orientation, .black)
        try t.play(move("e7e5"))
        XCTAssertEqual(t.duel.ply, 2)
        XCTAssertEqual(t.orientation, .white)
    }

    func testLocalFixedBoardAndMate() throws {
        for rotate in [false,true] {
            var t = try SharedTable(chapterID: episodeID, rotate: rotate)
            for u in ["f2f3","e7e5","g2g4","d8h4"] {
                try t.play(move(u))
                if !rotate { XCTAssertEqual(t.orientation,.white); XCTAssertFalse(t.waitingForHandoff) }
                if t.duel.ply < 4 { t.handOver() }
            }
            XCTAssertFalse(t.waitingForHandoff)
            XCTAssertEqual(t.duel.game.status,.checkmate(winner:.black))
            XCTAssertNil(t.duel.nextIndex)
            XCTAssertThrowsError(try t.play(move("a2a3")))
        }
    }

    func testStaleForkDuplicateAndRecovery() throws {
        let a = try play("e2e4"), b = try play("e2e4 e7e5 g1f3"), fork = try play("d2d4")
        let updated = try read(b.encode(limit: limit), previous: a)
        XCTAssertEqual(updated.game.pgn, b.game.pgn)
        XCTAssertEqual(try read(b.encode(limit: limit),previous:updated).ply, 3)
        XCTAssertThrowsError(try read(a.encode(limit: limit),previous:b))
        XCTAssertThrowsError(try read(fork.encode(limit: limit),previous:a))
        XCTAssertThrowsError(try read(b.encode(limit: limit), id:"other"))
    }

    func testBadRecords() throws {
        let bytes = try play("e2e4").encode(limit: limit)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String:Any])
        for (k,v) in [("ply",3 as Any), ("v",2 as Any), ("chapterID","x" as Any),
                      ("moves",["e2e5"] as Any), ("whiteIndex",7 as Any), ("moves",["x"] as Any)] {
            var invalid = json
            invalid[k] = v
            XCTAssertThrowsError(try read(JSONSerialization.data(withJSONObject: invalid)))
        }
        XCTAssertThrowsError(try read(Data()))
        XCTAssertThrowsError(try make().encode(limit:2))
        XCTAssertThrowsError(try Duel.restore(bytes, matchID:"m", chapters:[episodeID], limit:2))
    }

    func testNoReplayPastMate() throws {
        let d = try play("f2f3 e7e5 g2g4 d8h4")
        var j = try XCTUnwrap(JSONSerialization.jsonObject(with: d.encode(limit: limit)) as? [String:Any])
        j["moves"] = d.game.moves.map(\.uci) + ["a2a3"]
        j["ply"] = 5
        XCTAssertThrowsError(try read(JSONSerialization.data(withJSONObject: j)))
    }

    func testRepetitionSurvivesFreshLoad() throws {
        let d = try play("g1f3 g8f6 f3g1 f6g8 g1f3 g8f6 f3g1 f6g8")
        XCTAssertEqual(d.game.status,.draw(.threefold))
        XCTAssertNil(d.nextIndex)
        XCTAssertTrue(d.pgn(event:"Mecz").contains("1/2-1/2"))
    }

    func testCastlingEnPassantAndPromotion() throws {
        let c = try play("e2e4 e7e5 g1f3 b8c6 f1c4 g8f6 e1g1")
        XCTAssertTrue(c.game.pgn.contains("O-O"))
        let ep = try play("e2e4 a7a6 e4e5 d7d5 e5d6")
        XCTAssertNil(ep.game.position[try XCTUnwrap(Square("d5"))])
        let first = "a2a4 h7h5 a4a5 h5h4 a5a6 h4h3 a6b7 h3g2"
        for kind in ["q","n","r","b"] {
            let d = try play(first+" b7a8"+kind)
            XCTAssertEqual(d.game.moves.last?.uci, "b7a8"+kind)
            XCTAssertEqual(try Game(pgn:d.pgn(event:"Awans")).position.fen, d.game.position.fen)
        }
    }

    func testSeparateReadersAndServiceResult() throws {
        let d = try play("f2f3 e7e5 g2g4 d8h4")
        let chapter = try XCTUnwrap(Chronicle.polish().chapter(episodeID))
        let a = try XCTUnwrap(chapter.afterGame(d.game,human:.white,mode:.full))
        let b = try XCTUnwrap(chapter.afterGame(d.game,human:.black,mode:.full))
        XCTAssertEqual(a.history,b.history)
        XCTAssertEqual(b.note?.label,"2... Qh4#")
        XCTAssertNil(a.note)
        let unfinished = try play("e2e4")
        XCTAssertTrue(unfinished.pgn(event:"Mecz",serviceWinner:.white).contains("1-0"))
        XCTAssertEqual(unfinished.game.status, .ongoing)
    }
}
