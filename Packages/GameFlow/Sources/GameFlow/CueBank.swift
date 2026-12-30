import Foundation

public enum SoundCue: String, Sendable {
    case select, step, plate, hoof, cloth, mail, contact, pavise, landing, embers, promote, check
    case ambienceWind = "ambience_wind", crowdIdle = "crowd_idle", cheerCrowd = "cheer_crowd"
    case hornStart = "horn_start", hornVictory = "horn_victory", drumCheck = "drum_check"
    case steelClash = "steel_clash", bodyFall = "body_fall", footstepsArmor = "footsteps_armor"

    public var isCrowd: Bool { self == .crowdIdle || self == .cheerCrowd }
}

public struct SoundSettings: Equatable, Sendable {
    public static let enabledKey = "soundEnabled"
    public static let crowdKey = "soundCrowd"
    public static let effectsKey = "soundEffectsVolume"
    public static let ambienceKey = "soundAmbienceVolume"
    public let enabled: Bool
    public let crowd: Bool
    private let effects, ambience: Float

    public static func read(_ defaults: UserDefaults = .standard) -> Self {
        func level(_ key: String) -> Float {
            min(1, max(0, (defaults.object(forKey: key) as? NSNumber)?.floatValue ?? 1))
        }
        return Self(enabled: defaults.object(forKey: enabledKey) == nil || defaults.bool(forKey: enabledKey),
                    crowd: defaults.bool(forKey: crowdKey),
                    effects: level(effectsKey), ambience: level(ambienceKey))
    }

    public func level(for cue: SoundCue) -> Float {
        guard enabled, !cue.isCrowd || crowd else { return 0 }
        return cue.isCrowd || cue == .ambienceWind ? ambience : effects
    }
}

/// One shuffle bag per group, kept for the whole audio session, including 2D.
public struct CueBank {
    public struct Track: Decodable, Sendable {
        public let file: String
        let group: String
        public let gain: Float
    }

    private struct Manifest: Decodable { let files: [Track] }
    private struct Pool {
        var files: [Track] = []
        var remaining: [Track] = []
        var last: String?
        var lastTime = -Double.infinity

        mutating func preview() -> Track? {
            if remaining.isEmpty {
                remaining = files.shuffled()
                if remaining.count > 1, remaining.last?.file == last {
                    remaining.swapAt(0, remaining.count - 1)
                }
            }
            return remaining.last
        }

        mutating func draw(at time: TimeInterval) -> Track? {
            if files.count == 1, files.first?.group != SoundCue.ambienceWind.rawValue, time - lastTime < 1 { return nil }
            guard let track = preview() else { return nil }
            remaining.removeLast()
            last = track.file
            lastTime = time
            return track
        }
    }

    private var pools: [SoundCue: Pool] = [:]
    private var lastFallback: [String: TimeInterval] = [:]

    public init(manifest: Data?, chapter: Data? = nil, isAvailable: (String) -> Bool) {
        load(manifest, isAvailable: isAvailable)
        load(chapter, isAvailable: isAvailable)
    }

    private mutating func load(_ manifest: Data?, isAvailable: (String) -> Bool) {
        var replaced = Set<SoundCue>()
        guard let manifest, let rows = try? JSONDecoder().decode(Manifest.self, from: manifest) else { return }
        var seen = Set<String>()
        for row in rows.files {
            guard let cue = SoundCue(rawValue: row.group), row.file.hasPrefix("sk_\(row.group)_"),
                  row.file.hasSuffix(".m4a"), !row.file.contains("/"), !row.file.contains(".."),
                  (0...1).contains(row.gain), isAvailable(row.file), seen.insert(row.file).inserted else { continue }
            if replaced.insert(cue).inserted { pools[cue] = Pool() }
            pools[cue, default: Pool()].files.append(row)
        }
    }

    public mutating func next(_ cue: SoundCue, at time: TimeInterval) -> Track? {
        if pools[cue] != nil { return pools[cue]?.draw(at: time) }
        guard let track = preview(cue) else { return nil }
        if track.group != cue.rawValue {
            if let last = lastFallback[track.file], time - last < 1 { return nil }
            lastFallback[track.file] = time
        }
        return track
    }

    /// Prepare a decoder before contact without consuming a sample on skip/cancel.
    public mutating func preview(_ cue: SoundCue) -> Track? {
        if pools[cue] != nil { return pools[cue]?.preview() }
        // The original recordings also cover missing groups in a partial installation.
        let original: (SoundCue, Float)
        switch cue {
        case .step, .plate, .hoof, .landing, .footstepsArmor: original = (.footstepsArmor, 0.3)
        case .contact, .pavise, .steelClash: original = (.steelClash, 0.8)
        case .embers, .bodyFall: original = (.bodyFall, 0.55)
        case .check, .drumCheck: original = (.drumCheck, 0.65)
        case .ambienceWind: original = (cue, 0.12)
        case .crowdIdle: original = (cue, 0.07)
        case .cheerCrowd: original = (cue, 0.5)
        case .hornStart: original = (cue, 0.65)
        case .hornVictory: original = (cue, 0.75)
        case .select, .cloth, .mail, .promote: return nil
        }
        return Track(file: original.0.rawValue + ".m4a", group: original.0.rawValue, gain: original.1)
    }
}
