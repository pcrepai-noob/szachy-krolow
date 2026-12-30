import ChessCore
import Foundation

/// A participant is a stable position in the two-element GameKit participant array.
/// Do not store names, account identifiers, portraits or reading history in the wire data.
public enum DuelIssue: Error, Equatable, Sendable {
    case unsupported, wrongMatch, unknownChapter, invalidSeat, wrongTurn, malformed
    case incompatibleHistory, stale, illegalMove, over, tooLarge, handoff
}

private struct Record: Codable {
    let v: Int
    let turnDays: Int?
    let matchID: String
    let chapterID: String
    let whiteIndex: Int
    let ply: Int
    let moves: [String]
}

public struct Duel: Sendable {
    public let turnDays: Int?
    public let matchID: String
    public let chapterID: String
    public let whiteIndex: Int
    public private(set) var game: Game
    public var ply: Int { game.moves.count }
    public var nextIndex: Int? {
        game.status == .ongoing ? index(of: game.position.sideToMove) : nil
    }
    public func index(of side: Side) -> Int { side == .white ? whiteIndex : 1 - whiteIndex }
    public func side(for index: Int) throws -> Side {
        guard (0...1).contains(index) else { throw DuelIssue.invalidSeat }
        return index == whiteIndex ? .white : .black
    }

    public init(matchID: String, chapterID: String, whiteIndex: Int, turnDays: Int? = nil) throws {
        if let turnDays, ![1, 3, 7].contains(turnDays) { throw DuelIssue.malformed }
        self.turnDays = turnDays
        guard !matchID.isEmpty else { throw DuelIssue.wrongMatch }
        guard !chapterID.isEmpty else { throw DuelIssue.unknownChapter }
        guard (0...1).contains(whiteIndex) else { throw DuelIssue.invalidSeat }
        self.matchID = matchID
        self.chapterID = chapterID
        self.whiteIndex = whiteIndex
        self.game = Game()
    }

    fileprivate init(localGame: Game, id: String, chapterID: String) throws {
        try self.init(matchID: id, chapterID: chapterID, whiteIndex: 0)
        guard localGame.start.fen == Position.start.fen, localGame.resultMarker == "*" else { throw DuelIssue.over }
        game = localGame
    }

    /// The caller can display a proposal only after the backend has accepted it.
    public func playing(_ move: Move, by index: Int) throws -> Self {
        guard let current = nextIndex else { throw DuelIssue.over }
        guard current == index else { throw DuelIssue.wrongTurn }
        var result = self
        do { try result.game.play(move) } catch { throw DuelIssue.illegalMove }
        return result
    }

    public func encode(limit: Int) throws -> Data {
        let wire = Record(v: turnDays == nil ? 1 : 2, turnDays: turnDays, matchID: matchID, chapterID: chapterID,
                          whiteIndex: whiteIndex, ply: ply, moves: game.moves.map(\.uci))
        let data = try JSONEncoder().encode(wire)
        guard data.count <= limit else { throw DuelIssue.tooLarge }
        return data
    }

    public static func restore(_ data: Data, matchID: String, chapters: Set<String>,
                               limit: Int, previous: Duel? = nil) throws -> Self {
        guard data.count <= limit else { throw DuelIssue.tooLarge }
        guard let r = try? JSONDecoder().decode(Record.self, from: data),
              r.ply == r.moves.count else { throw DuelIssue.malformed }
        guard (r.v == 1 && r.turnDays == nil) || (r.v == 2 && r.turnDays != nil) else { throw DuelIssue.unsupported }
        guard r.matchID == matchID else { throw DuelIssue.wrongMatch }
        guard chapters.contains(r.chapterID) else { throw DuelIssue.unknownChapter }
        var result: Duel
        if let previous {
            guard previous.matchID == matchID, previous.chapterID == r.chapterID,
                  previous.whiteIndex == r.whiteIndex, previous.turnDays == r.turnDays else { throw DuelIssue.incompatibleHistory }
            guard r.ply >= previous.ply else { throw DuelIssue.stale }
            guard r.moves.starts(with: previous.game.moves.map(\.uci)) else {
                throw DuelIssue.incompatibleHistory
            }
            result = previous
        } else {
            result = try Duel(matchID: matchID, chapterID: r.chapterID, whiteIndex: r.whiteIndex, turnDays: r.turnDays)
        }
        for uci in r.moves.dropFirst(result.ply) {
            guard let m = Move(uci: uci), m.uci == uci else { throw DuelIssue.illegalMove }
            guard result.game.status == .ongoing else { throw DuelIssue.over }
            do { try result.game.play(m) } catch { throw DuelIssue.illegalMove }
        }
        return result
    }

    /// A valid but obsolete board never grants permission to send another turn.
    public func canSend(localIndex: Int, currentIndex: Int?, serviceEnded: Bool) -> Bool {
        !serviceEnded && nextIndex == localIndex && currentIndex == localIndex
    }

    public func pgn(event: String, serviceWinner: Side? = nil) -> String {
        var copy = game
        copy.tags["Event"] = event
        if let turnDays { copy.tags["TimeControl"] = "1/\(turnDays * 86400)" }
        copy.tags["White"] = "Białe"
        copy.tags["Black"] = "Czarne"
        if game.status == .ongoing, let winner = serviceWinner {
            copy.tags["Result"] = winner == .white ? "1-0" : "0-1"
        }
        return copy.pgn
    }
}

/// A local table uses the same legal moves as a network match and never asks an engine.
public struct SharedTable: Sendable {
    public private(set) var duel: Duel
    public let rotate: Bool
    public private(set) var waitingForHandoff = false
    public var orientation: Side { rotate ? duel.game.position.sideToMove : .white }
    public init(chapterID: String, rotate: Bool) throws {
        self.duel = try Duel(matchID: UUID().uuidString, chapterID: chapterID, whiteIndex: 0)
        self.rotate = rotate
    }
    public init(restoring game: Game, id: String, chapterID: String, rotate: Bool, handoff: Bool) throws {
        guard !handoff || (rotate && !game.moves.isEmpty) else { throw DuelIssue.handoff }
        duel = try Duel(localGame: game, id: id, chapterID: chapterID)
        self.rotate = rotate
        waitingForHandoff = handoff
    }

    public mutating func play(_ move: Move) throws {
        guard !waitingForHandoff else { throw DuelIssue.handoff }
        guard let seat = duel.nextIndex else { throw DuelIssue.over }
        duel = try duel.playing(move, by: seat)
        waitingForHandoff = rotate && duel.game.status == .ongoing
    }
    public mutating func handOver() { waitingForHandoff = false }
}
