import ChessCore
import Foundation

public enum CampaignDifficulty: String, CaseIterable, Codable, Sendable {
    case squire, knight, king

    public var easier: Self? {
        switch self {
        case .king: .knight
        case .knight: .squire
        case .squire: nil
        }
    }
}

public struct CampaignProgress: Codable, Equatable, Sendable {
    public var difficulty: CampaignDifficulty = .knight
    public private(set) var victories: [String] = []

    public init() {}

    // The catalogue determines the order. Replays and reading the chronicle never advance it.
    public mutating func record(_ status: GameStatus, chapterID: String, order: [String]) {
        guard status == .checkmate(winner: .white),
              order.dropFirst(victories.count).first == chapterID else { return }
        victories.append(chapterID)
    }

    public static func restore(_ data: Data, order: [String]) -> Self? {
        guard let progress = try? JSONDecoder().decode(Self.self, from: data),
              order.starts(with: progress.victories) else { return nil }
        return progress
    }
}
