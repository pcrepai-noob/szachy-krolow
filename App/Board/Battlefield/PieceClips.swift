import Foundation
import GameFlow
import RealityKit

@MainActor
struct PieceClips {
    struct Clip {
        let animation: AnimationResource
        let duration: TimeInterval
    }

    private static var cache: [String: PieceClips] = [:]
    private static var unavailable: Set<String> = []

    static func resetCache() {
        cache.removeAll()
        unavailable.removeAll()
    }

    let walk: Clip
    let jump: Clip?
    let idle: Clip
    let cheer: Clip?
    let attack: Clip
    let death: Clip
    let kneel: Clip?
    let impact: Double
    var attackImpactTime: TimeInterval { attack.duration * impact }

    static func load(for piece: Entity) -> PieceClips? {
        let asset = piece.name
        if let cached = cache[asset] { return cached }
        guard !unavailable.contains(asset),
              let source = piece.children.first?.children.first?.availableAnimations.first else { return nil }
        do {
            let times: [String: [Double]]
            let folder = BattlefieldModels.usesArenaClips(asset) ? "GrunwaldArena" : "pieces"
            if let url = Bundle.main.url(forResource: asset, withExtension: "clips.json", subdirectory: folder) {
                times = try JSONDecoder().decode([String: [Double]].self, from: Data(contentsOf: url))
            } else {
                unavailable.insert(asset)
                return nil
            }
            func clip(_ name: String, fraction: Double = 1, fill: AnimationFillMode = []) throws -> Clip {
                guard let range = times[name], range.count == 2,
                      range.allSatisfy({ $0.isFinite }), range[0] >= 0, range[1] > range[0] else {
                    throw CocoaError(.coderInvalidValue)
                }
                let duration = (range[1] - range[0]) * fraction
                let animation = try AnimationResource.generate(with: AnimationView(source: source.definition,
                    fillMode: fill, trimStart: range[0], trimEnd: range[0] + duration))
                return Clip(animation: animation, duration: duration)
            }
            let clips = try PieceClips(walk: clip("walk"),
                jump: times["jump"] == nil ? nil : clip("jump", fill: .forwards), idle: clip("idle"),
                cheer: times["cheer"] == nil ? nil : clip("cheer"),
                attack: clip("attack", fill: .forwards), death: clip("death", fill: .forwards),
                // Trim before the king starts rising, so resuming can never make him stand up.
                kneel: times["kneel"] == nil ? nil : clip("kneel", fraction: 0.45, fill: .forwards),
                impact: MotionTiming.impact(asset))
            cache[asset] = clips
            return clips
        } catch {
            unavailable.insert(asset)
            #if DEBUG
            print("Battlefield: cannot trim \(asset) animations: \(error)")
            #endif
            return nil
        }
    }
}
