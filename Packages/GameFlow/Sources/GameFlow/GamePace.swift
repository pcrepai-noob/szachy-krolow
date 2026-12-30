import Foundation

public enum GamePace: String, CaseIterable, Sendable {
    case match, cinematic, fast

    public static let key = "gamePace"
    public func save(_ defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.key)
    }

    func seconds(_ match: Double, _ cinematic: Double, _ fast: Double) -> Double {
        switch self {
        case .match: match
        case .cinematic: cinematic
        case .fast: fast
        }
    }
}

public struct PaceSettings: Sendable {
    let saved: GamePace?
    let fast: Bool?
    let closeups: Bool?

    public static func read(_ defaults: UserDefaults = .standard) -> Self {
        Self(saved: defaults.string(forKey: GamePace.key).flatMap(GamePace.init),
             fast: defaults.object(forKey: "fastPlay") as? Bool,
             closeups: defaults.object(forKey: "duelCloseups") as? Bool)
    }

    // Reading the old switches is a migration without a write. Only a tap saves gamePace.
    public var selection: GamePace {
        if let saved { return saved }
        if fast == nil && closeups == nil { return .match }
        if fast ?? true { return .fast }
        return (closeups ?? true) ? .cinematic : .match
    }

    public func options(for chapter: String) -> (pace: GamePace?, fastPlay: Bool, duelCloseups: Bool) {
        let pace = GrunwaldLook.forChapter(chapter) == .oversized ? selection : nil
        if let saved { return (pace, saved == .fast, saved == .cinematic) }
        return (pace, fast ?? true, closeups ?? true)
    }
}
