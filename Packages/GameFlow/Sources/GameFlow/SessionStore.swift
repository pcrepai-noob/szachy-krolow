import ChessCore
import Foundation
import CryptoKit

public struct SessionInfo: Codable, Equatable, Sendable {
    public enum Mode: String, Codable, Sendable { case solo, local, campaign }
    public let id: UUID
    public let mode: Mode
    public let chapterID: String
    private let white: Bool
    public var human: Side { white ? .white : .black }
    public let level: String?
    public let rotate: Bool

    public init(id: UUID, chapterID: String, human: Side, level: String) {
        self.id = id
        self.chapterID = chapterID
        self.mode = .solo
        self.white = human == .white
        self.level = level
        self.rotate = false
    }

    public init(id: UUID, chapterID: String, rotate: Bool) {
        self.id = id
        self.chapterID = chapterID
        self.mode = .local
        self.white = true
        self.level = nil
        self.rotate = rotate
    }

    public init(id: UUID, chapterID: String, campaign: CampaignDifficulty) {
        self.id = id
        self.chapterID = chapterID
        self.mode = .campaign
        self.white = true
        self.level = campaign.rawValue
        self.rotate = false
    }

    public var campaignDifficulty: CampaignDifficulty? {
        mode == .campaign ? level.flatMap(CampaignDifficulty.init(rawValue:)) : nil
    }
}

public struct SavedMatch: Sendable {
    public let info: SessionInfo
    public let game: Game
    public let handoff: Bool
    public let clock: ClockState?
}

// The disk copy is independent of the scene and contains no Game Center credentials or data.
@MainActor
public struct SessionStore {
    public static let shared = SessionStore(directory: URL.applicationSupportDirectory.appending(path: "Partie"))
    private let directory: URL
    public init(directory: URL) { self.directory = directory }

    private struct Record: Codable {
        let version: Int
        let info: SessionInfo
        let start: String
        let moves: [String]
        let current: String
        let result: String
        let handoff: Bool
        let clock: ClockState?
    }

    private struct Envelope: Codable {
        let record: Record
        let sha256: Data
    }

    private func digest(_ record: Record) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return Data(SHA256.hash(data: try encoder.encode(record)))
    }

    private func verified(_ data: Data, mode: SessionInfo.Mode) throws -> Record {
        let envelope = try JSONDecoder().decode(Envelope.self, from: data)
        let record = envelope.record
        guard record.version == 1, record.info.mode == mode,
              try digest(record) == envelope.sha256 else { throw CocoaError(.fileReadCorruptFile) }
        return record
    }

    private func url(_ mode: SessionInfo.Mode) -> URL {
        directory.appendingPathComponent(mode.rawValue + ".json")
    }

    public func resetCampaign() throws {
        let file = url(.campaign)
        for item in [file.appendingPathExtension("bak"), file] where FileManager.default.fileExists(atPath: item.path) {
            try FileManager.default.removeItem(at: item)
        }
    }

    public func save(_ game: Game, info: SessionInfo, handoff: Bool = false, clock: ClockState? = nil) throws {
        let record = Record(version: 1, info: info, start: game.start.fen, moves: game.moves.map(\.uci),
                            current: game.position.fen, result: game.resultMarker, handoff: handoff, clock: clock)
        let bytes = try JSONEncoder().encode(Envelope(record: record, sha256: digest(record)))
        let file = url(info.mode)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: file.path) {
            let previous = try Data(contentsOf: file)
            // Never replace a healthy backup with unreadable bytes.
            if (try? verified(previous, mode: info.mode)) != nil {
                try previous.write(to: file.appendingPathExtension("bak"), options: .atomic)
            } else {
                try previous.write(to: file.appendingPathExtension(UUID().uuidString + ".damaged"), options: .atomic)
            }
        }
        try bytes.write(to: file, options: .atomic)
    }

    public func read(_ mode: SessionInfo.Mode, accepts: (SessionInfo) -> Bool = { _ in true })
        -> (match: SavedMatch?, warning: String?) {
        let file = url(mode)
        let backup = file.appendingPathExtension("bak")
        let manager = FileManager.default
        var issue: String?
        for candidate in [file, backup] where manager.fileExists(atPath: candidate.path) {
            do {
                let saved = try decode(Data(contentsOf: candidate), mode: mode)
                guard accepts(saved.info) else { throw CocoaError(.fileReadCorruptFile) }
                let warning = candidate == backup ? "Odczytano poprzednią kopię zapisu. Sprawdź pozycję." : nil
                return (saved.game.resultMarker == "*" ? saved : nil, warning)
            } catch {
                issue = "Nie można odtworzyć partii. Pliki zachowano do odzyskania."
            }
        }
        return (nil, issue)
    }

    private func decode(_ data: Data, mode: SessionInfo.Mode) throws -> SavedMatch {
        let bad = CocoaError(.fileReadCorruptFile)
        let r = try verified(data, mode: mode)
        guard !r.info.chapterID.isEmpty, r.clock?.valid != false,
              let start = Position(fen: r.start), start.fen == r.start,
              mode == .solo || r.start == Position.start.fen else { throw bad }
        switch mode {
        case .solo:
            guard r.info.level?.isEmpty == false, !r.info.rotate else { throw bad }
        case .local:
            guard r.info.level == nil else { throw bad }
        case .campaign:
            guard r.info.campaignDifficulty != nil, r.info.human == .white,
                  !r.info.rotate, r.clock == nil else { throw bad }
        }
        var game = Game(start: start)
        for uci in r.moves {
            guard let move = Move(uci: uci), move.uci == uci else { throw bad }
            try game.play(move)
        }
        // A resignation can end an otherwise playable position.
        if game.status == .ongoing, ["1-0", "0-1", "1/2-1/2"].contains(r.result) {
            game.tags["Result"] = r.result
        }
        guard game.position.fen == r.current, game.resultMarker == r.result,
              !r.handoff || (mode == .local && r.info.rotate && !r.moves.isEmpty && game.resultMarker == "*")
        else { throw bad }
        return SavedMatch(info: r.info, game: game, handoff: r.handoff, clock: r.clock)
    }
}
