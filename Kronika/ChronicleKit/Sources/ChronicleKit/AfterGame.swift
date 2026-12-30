import ChessCore
import Foundation

public enum StoryMode: String, Codable, Sendable, CaseIterable {
    case silent, brief, full
}

public enum Motif: String, Codable, Sendable {
    case promotion, castle, capture, check, king, queen, rook, bishop, knight, pawn
    private static let order: [Self] = [.promotion,.castle,.king,.queen,.rook,.knight,.bishop,.check,.capture,.pawn]
    fileprivate var priority: Int { Self.order.firstIndex(of: self) ?? Self.order.count }

    public static func detect(_ move: Move, before: Position) -> [Self] {
        guard let man = before[move.from], let after = before.applying(move) else { return [] }
        var result: [Self] = []
        if move.promotion != nil { result.append(.promotion) }
        if man.kind == .king, abs(move.to.file - move.from.file) == 2 { result.append(.castle) }
        if before[move.to] != nil || (man.kind == .pawn && move.to.file != move.from.file) {
            result.append(.capture)
        }
        if after.isInCheck { result.append(.check) }
        switch man.kind {
        case .king: result.append(.king)
        case .queen: result.append(.queen)
        case .rook: result.append(.rook)
        case .knight: result.append(.knight)
        case .pawn: result.append(.pawn)
        case .bishop: result.append(.bishop)
        }
        return result.sorted { $0.priority < $1.priority }
    }
}

public struct MoveNote: Sendable {
    public let ply: Int
    public let san, uci, label: String
    public let motif: Motif
}

public struct AfterGame: Sendable {
    public let outcome: GameStatus
    public let history: String
    public let card: StoryCard?
    public let note: MoveNote?
    public let reflection: Reflection?
}

extension Chapter {
    /// Evaluate once, after the game, using the same starting position that was passed to GameViewModel.
    /// No callbacks, UI, engine search or changes to the PGN.
    public func afterGame(_ game: Game, human: Side, start: Position = .start,
                          mode: StoryMode = .brief, read: Set<String> = []) -> AfterGame? {
        guard mode != .silent, game.status != .ongoing else { return nil }
        let base = AfterGame(outcome: game.status, history: epilogue, card: nil, note: nil, reflection: nil)
        guard mode == .full else { return base }

        var position = start
        let full = Int(start.fen.split(separator: " ")[5]) ?? 1
        let offset = start.sideToMove == .black ? 1 : 0
        var choice: (StoryCard, MoveNote, Int)?
        for (i, move) in game.moves.enumerated() {
            guard let next = position.applying(move) else { return base }
            if position.sideToMove == human {
                for motif in Motif.detect(move, before: position) {
                    for card in cards where card.triggers.contains(motif) {
                        let score = (read.contains(card.id) ? 100 : 0) + motif.priority
                        if let choice, score >= choice.2 { continue }
                        let san = position.san(move)
                        let number = full + (i + offset) / 2
                        let label = "\(number)" + (human == .white ? ". " : "... ") + san
                        let note = MoveNote(ply: i + 1, san: san, uci: move.uci, label: label, motif: motif)
                        choice = (card, note, score)
                    }
                }
            }
            position = next
        }
        guard position.fen == game.position.fen else { return base }
        let fallback = cards.first { !read.contains($0.id) } ?? cards.first
        return AfterGame(outcome: game.status, history: epilogue, card: choice?.0 ?? fallback,
                         note: choice?.1, reflection: reflection)
    }
}

/// Persist per device if desired. Marks readings only in response to an explicit action.
public struct ReadingLog: Codable, Equatable, Sendable {
    public var selectedID: String
    public var mode: StoryMode
    public var read: Set<String> = []
    public var solved: Set<String> = []
    public var completed: Set<String> = []
    /// Card index last opened in each reading path. Optional, so logs saved by 1.4 still decode.
    public var places: [String: Int]?
    public init(selectedID: String = "grunwald-1410", mode: StoryMode = .brief) {
        self.selectedID = selectedID
        self.mode = mode
    }
    public mutating func reconcile(with catalog: Chronicle) {
        let ids = Set(catalog.chapters.map(\.id))
        if !ids.contains(selectedID) {
            selectedID = catalog.chapter("grunwald-1410")?.id ?? catalog.chapters.first?.id ?? ""
        }
        read.formIntersection(Set(catalog.chapters.flatMap { $0.cards.map(\.id) }))
        solved.formIntersection(ids)
        completed.formIntersection(ids)
        if let saved = places {
            var kept: [String: Int] = [:]
            for path in catalog.paths {
                if let index = saved[path.id], path.cards.indices.contains(index) { kept[path.id] = index }
            }
            places = kept.isEmpty ? nil : kept
        }
    }

    /// Only an explicit reader action calls this. Showing a card never marks it.
    public mutating func markRead(_ cardID: String) { read.insert(cardID) }

    /// Remembers where the reader stopped in a path.
    public mutating func open(_ path: ReadingPath, at index: Int) {
        guard path.cards.indices.contains(index) else { return }
        var next = places ?? [:]
        next[path.id] = index
        places = next
    }

    /// The saved place, else the first unread card, else the start.
    public func resumeIndex(in path: ReadingPath) -> Int {
        if let saved = places?[path.id], path.cards.indices.contains(saved) { return saved }
        return path.cards.firstIndex { !read.contains($0) } ?? 0
    }

    public func progress(of path: ReadingPath) -> Int { path.cards.filter(read.contains).count }
}

extension Chronicle {
    /// Chapter that owns a card, so a path can cross eras.
    public func chapter(owning cardID: String) -> Chapter? {
        chapters.first { $0.cards.contains { $0.id == cardID } }
    }
}
