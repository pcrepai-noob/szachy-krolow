import Foundation
import ChessCore
import XCTest
@testable import ChronicleKit

final class ChronicleTests: XCTestCase {
    private func game(_ moves: String, from start: Position = .start) throws -> Game {
        var g = Game(start: start)
        for u in moves.split(separator: " ") {
            let m = try XCTUnwrap(Move(uci: String(u)))
            try g.play(m)
        }
        return g
    }

    private func grunwald() throws -> Chapter {
        try XCTUnwrap(Chronicle.polish().chapter("grunwald-1410"))
    }

    func testContent() throws {
        let c = try Chronicle.polish()
        XCTAssertEqual(c.eras.count, 3)
        XCTAssertEqual(c.chapters.map(\.year), [972,1017,1345,1410,1514,1683])
        XCTAssertEqual(c.chapters.flatMap(\.cards).count, 18)
        XCTAssertEqual(c.paths.count, 4)
        XCTAssertEqual(c.sources.count, 26)
        XCTAssertEqual(c.chapters.prefix(2).map(\.title), ["książę","książę"])
        let ids = c.chapters.flatMap { $0.refs + $0.cards.flatMap(\.refs) + $0.reflection.refs }
        XCTAssertEqual(Set(ids), Set(c.sources.map(\.id)))
        for ch in c.chapters {
            XCTAssertNotEqual(ch.army(.white).id, ch.army(.black).id)
            XCTAssertTrue(ch.prologue.count < 270)
            XCTAssertTrue(ch.epilogue.count < 320)
            XCTAssertEqual(c.references(ch.refs).count, ch.refs.count)
        }
        for path in c.paths { XCTAssertEqual(path.cards.compactMap(c.card).count, path.cards.count) }
    }

    func testAllChaptersHaveSeparate3DWorlds() throws {
        let c = try Chronicle.polish()
        let all = Set(c.chapters.flatMap(\.themes3D))
        XCTAssertEqual(all.count, 8)
        XCTAssertEqual(c.chapters.count, 6)
        for chapter in c.chapters {
            let expected = chapter.year == 1410 ? "grunwald-choragwie" : chapter.id
            XCTAssertEqual(chapter.availableTheme(preferred: nil, complete: all), expected)
            let other = all.subtracting(chapter.themes3D)
            XCTAssertNil(chapter.availableTheme(preferred: other.first, complete: other))
        }
    }

    func testNoBorrowedScenery() throws {
        let c = try Chronicle.polish()
        let id = "grunwald-burza"
        let all: Set<String> = [id,"grunwald-choragwie","wrong"]
        for ch in c.chapters {
            XCTAssertNil(ch.availableTheme(preferred: id, complete: []))
            let pick = ch.availableTheme(preferred: id, complete: all)
            XCTAssertEqual(pick, ch.year == 1410 ? id : nil)
        }
        XCTAssertEqual(try grunwald().availableTheme(preferred: "wrong", complete: all), "grunwald-choragwie")
    }

    func testBadReferencesAndSchema() throws {
        let data = try JSONEncoder().encode(Chronicle.polish())
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String:Any])
        for pair: (String,Any) in [("sources", [] as [String]), ("schemaVersion", 4), ("eras", [] as [String])] {
            var bad = object
            bad[pair.0] = pair.1
            let bytes = try JSONSerialization.data(withJSONObject: bad)
            XCTAssertThrowsError(try Chronicle.decode(bytes))
        }
        object["chapters"] = "bad"
        XCTAssertThrowsError(try Chronicle.decode(JSONSerialization.data(withJSONObject: object)))
    }

    func testSaveAndRecovery() throws {
        var state = ReadingLog(selectedID: "vanished", mode: .full)
        state.read = ["most","ghost"]
        state.solved = ["orsza-1514","not-a-chapter"]
        state.completed.insert("niemcza-1017")
        state = try JSONDecoder().decode(ReadingLog.self, from: JSONEncoder().encode(state))
        state.reconcile(with: try Chronicle.polish())
        XCTAssertEqual(state.read, ["most"])
        XCTAssertEqual(state.solved, ["orsza-1514"])
        XCTAssertEqual(state.selectedID, "grunwald-1410")
        XCTAssertEqual(state.completed, ["niemcza-1017"])
        XCTAssertEqual(state.mode, .full)
    }

    func testAllLinesInSessionAndPGN() throws {
        let c = try Chronicle.polish()
        XCTAssertEqual(c.chapters.map { $0.puzzle.lines.count }, [1,1,1,4,1,2])
        for ch in c.chapters {
            for (index,line) in ch.puzzle.lines.enumerated() {
                var session = try PuzzleSession(ch.puzzle)
                for i in stride(from: 0, to: line.count, by: 2) {
                    let ourMove = try XCTUnwrap(Move(uci: line[i]))
                    if i == line.count - 1 {
                        XCTAssertEqual(session.submit(ourMove, line: index), .solved)
                        XCTAssertEqual(session.submit(ourMove, line: index), .finished)
                    } else {
                        let reply = try XCTUnwrap(Move(uci: line[i+1]))
                        XCTAssertEqual(session.submit(ourMove, line: index), .replied(reply))
                    }
                }
                XCTAssertTrue(session.solved)
                XCTAssertEqual(session.game.moves.map(\.uci), line)
                XCTAssertEqual(try Game(pgn: session.game.pgn).position.fen, session.game.position.fen)
            }
        }
    }

    func testBadDataAndDefenceOmission() throws {
        let p = try grunwald().puzzle
        func broken(_ lines: [[String]]) -> Problem {
            Problem(name: p.name, cardID: p.cardID, fen: p.fen, hint: p.hint, why: p.why,
                    mateIn: p.mateIn, lines: lines)
        }
        XCTAssertThrowsError(try broken(Array(p.lines.dropLast())).validate())
        XCTAssertThrowsError(try broken(p.lines + [p.lines[0]]).validate())
        XCTAssertThrowsError(try broken([["a1a1"]]).validate())
    }

    func testPromotionAndMistakeLeaveStateIntact() throws {
        let p = try XCTUnwrap(Chronicle.polish().chapter("orsza-1514")?.puzzle)
        var s = try PuzzleSession(p)
        XCTAssertEqual(s.submit(try XCTUnwrap(Move(uci:"g7g8"))), .illegal)
        XCTAssertEqual(s.submit(try XCTUnwrap(Move(uci:"g7g8n"))), .tryAgain)
        XCTAssertEqual(s.game.position.fen, p.fen)
        XCTAssertTrue(s.game.moves.isEmpty)
        let reply = try XCTUnwrap(Move(uci:"d8d7"))
        XCTAssertEqual(s.submit(try XCTUnwrap(Move(uci:"g7g8q"))), .replied(reply))
        XCTAssertEqual(s.submit(try XCTUnwrap(Move(uci:"g8c8"))), .solved)
    }

    func testOnlyAfterRealEnd() throws {
        let c = try grunwald()
        let g = try game("f2f3 e7e5 g2g4 d8h4")
        let pgn = g.pgn
        XCTAssertNil(c.afterGame(try game("e2e4"), human: .white, mode: .full))
        XCTAssertNil(c.afterGame(g,human: .white,mode:.silent))
        let brief = try XCTUnwrap(c.afterGame(g,human:.white))
        XCTAssertEqual(brief.history,c.epilogue)
        XCTAssertNil(brief.note)
        XCTAssertNil(brief.card)
        let white = try XCTUnwrap(c.afterGame(g,human:.white,mode:.full))
        let black = try XCTUnwrap(c.afterGame(g,human:.black,mode:.full))
        XCTAssertEqual(white.history,black.history)
        XCTAssertNil(white.note)
        XCTAssertEqual(black.note?.label,"2... Qh4#")
        XCTAssertEqual(black.note?.ply,4)
        XCTAssertEqual(black.card?.id,"malbork")
        XCTAssertEqual(black.reflection?.question,c.reflection.question)
        XCTAssertEqual(g.pgn,pgn)
    }

    func testThreefoldAndChoiceOfUnreadCard() throws {
        let c = try grunwald()
        let g = try game("g1f3 g8f6 f3g1 f6g8 g1f3 g8f6 f3g1 f6g8")
        let output = try XCTUnwrap(c.afterGame(g,human:.white,mode:.full))
        XCTAssertEqual(output.outcome,.draw(.threefold))
        XCTAssertEqual(output.note?.label,"1. Nf3")
        XCTAssertEqual(output.card?.id,"most")
        let other = try game("e2e4 e7e5 g1f3 b8c6 f1c4 g8f6 e1g1 f6g8 f1e1 g8f6 e1f1 f6g8 f1e1 g8f6 e1f1")
        XCTAssertEqual(other.moves.count, 15)
        XCTAssertEqual(other.status, .draw(.threefold))
        XCTAssertEqual(c.afterGame(other,human:.white,mode:.full)?.note?.san, "O-O")
        XCTAssertEqual(c.afterGame(other,human:.white,mode:.full,read:["most"])?.card?.id,"odnowa")
    }

    func testSpecialMoves() throws {
        let before = try game("e2e4 a7a6 e4e5 d7d5").position
        let move = try XCTUnwrap(Move(uci:"e5d6"))
        XCTAssertTrue(Motif.detect(move,before:before).contains(.capture))
        XCTAssertTrue(Motif.detect(try XCTUnwrap(Move(uci:"a1a8")),before:before).isEmpty)
        let c = try XCTUnwrap(Chronicle.polish().chapter("niemcza-1017"))
        let b = try XCTUnwrap(Position(fen:c.puzzle.fen))
        let g = try game("d8d1",from:b)
        XCTAssertEqual(c.afterGame(g,human:.black,start:b,mode:.full)?.note?.label,"1... Rd1#")
        XCTAssertNil(c.afterGame(g,human:.black,mode:.full)?.note)
    }

    /// Independent of the stored solution lines. Search every legal first move and
    /// every legal defence recursively. A single refutation is enough to discard an attack.
    private func winning(_ pos: Position, in n: Int, firstOnly: Bool = false) -> [Move] {
        var found: [Move] = []
        for m in pos.legalMoves() {
            guard let next = pos.applying(m) else { continue }
            if n == 1 && !next.isInCheck { continue }
            let replies = next.legalMoves()
            if replies.isEmpty {
                if !next.isInCheck { continue }
            } else {
                if n == 1 { continue }
                if !replies.allSatisfy({ reply in
                    guard let node = next.applying(reply) else { return false }
                    return !winning(node,in:n-1,firstOnly:true).isEmpty
                }) { continue }
            }
            found.append(m)
            if firstOnly { return found }
        }
        return found
    }

    func testUniqueForcedMatesAgainstEveryDefence() throws {
        for chapter in try Chronicle.polish().chapters {
            let p = chapter.puzzle
            let start = try XCTUnwrap(Position(fen:p.fen))
            var visited = Set<String>()
            for line in p.lines {
                var pos = start
                for (i,u) in line.enumerated() {
                    if i.isMultiple(of:2), visited.insert(pos.fen).inserted {
                        let n = p.mateIn - i/2
                        XCTAssertEqual(winning(pos,in:n).map(\.uci),[u],chapter.place)
                        if n > 1 { XCTAssertTrue(winning(pos,in:n-1).isEmpty,chapter.place) }
                    }
                    pos = try XCTUnwrap(pos.applying(try XCTUnwrap(Move(uci:u))))
                }
            }
        }
    }
}

final class ReadingProgressTests: XCTestCase {
    func testOldLogWithoutPlacesStillDecodes() throws {
        let old = #"{"selectedID":"grunwald-1410","mode":"full","read":["korona"],"solved":[],"completed":[]}"#
        let log = try JSONDecoder().decode(ReadingLog.self, from: Data(old.utf8))
        XCTAssertEqual(log.mode, .full)
        XCTAssertEqual(log.read, ["korona"])
        XCTAssertNil(log.places)
    }

    func testPathResumesWhereReaderStoppedAndNeverMarksByDisplay() throws {
        let c = try Chronicle.polish()
        let path = try XCTUnwrap(c.paths.first { $0.id == "crown" })
        var log = ReadingLog()
        XCTAssertEqual(log.resumeIndex(in: path), 0)
        log.open(path, at: 2)
        XCTAssertTrue(log.read.isEmpty, "opening a card is not reading it")
        XCTAssertEqual(log.resumeIndex(in: path), 2)
        log.markRead(path.cards[2])
        XCTAssertEqual(log.progress(of: path), 1)
        let restored = try JSONDecoder().decode(ReadingLog.self, from: JSONEncoder().encode(log))
        XCTAssertEqual(restored.resumeIndex(in: path), 2)
        log.open(path, at: 99)
        XCTAssertEqual(log.resumeIndex(in: path), 2)
    }

    func testFirstUnreadIsDefaultAndReconcileDropsStalePlaces() throws {
        let c = try Chronicle.polish()
        let path = try XCTUnwrap(c.paths.first { $0.id == "treaty" })
        var log = ReadingLog()
        log.markRead(path.cards[0])
        XCTAssertEqual(log.resumeIndex(in: path), 1)
        log.places = ["treaty": 1, "gone": 0]
        log.reconcile(with: c)
        XCTAssertEqual(log.places, ["treaty": 1])
    }

    func testEveryPathCardHasAnOwningChapter() throws {
        let c = try Chronicle.polish()
        for path in c.paths {
            for id in path.cards { XCTAssertNotNil(c.chapter(owning: id), id) }
        }
        XCTAssertEqual(Set(c.paths.flatMap(\.cards).compactMap { c.chapter(owning: $0)?.eraID }).count, 3)
    }
}

final class AfterGameStartTests: XCTestCase {
    func testCustomStartKeepsMoveNote() throws {
        let chapter = try XCTUnwrap(Chronicle.polish().chapter("niemcza-1017"))
        let start = try XCTUnwrap(Position(fen: "6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1"))
        var game = Game(start: start)
        try game.play(XCTUnwrap(Move(uci: "d1d8")))
        XCTAssertEqual(game.start.fen, start.fen)
        let result = try XCTUnwrap(chapter.afterGame(game, human: .white, start: game.start, mode: .full))
        XCTAssertEqual(result.note?.uci, "d1d8")
        XCTAssertEqual(result.card?.id, "grod")
        XCTAssertNil(chapter.afterGame(game, human: .white, start: game.start, mode: .silent))
        XCTAssertNil(chapter.afterGame(game, human: .white, mode: .full)?.note, "wrong start gives no move note")
    }
}
