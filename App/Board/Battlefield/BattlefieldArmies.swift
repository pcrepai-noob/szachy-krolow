import ChessCore
import Foundation
import GameFlow
import RealityKit

@MainActor
final class BattlefieldArmies {
    let root = Entity()
    private var soldiers: [Soldier] = []
    private var elapsed: Float = 0
    private var whiteCheer: Float = 0
    private var blackCheer: Float = 0
    private var whiteSway: Float = 0
    private var blackSway: Float = 0
    private var victoriousSide: Side?
    private var motionEnabled = true

    private struct Soldier {
        let entity: Entity
        let side: Side
        let position: SIMD3<Float>
        let heading: simd_quatf
        let phase: Float
        var animation: AnimationPlaybackController?
        let clips: PieceClips?
        let speed: Float
    }

    func build(human: Side, prefix: String = "", groundY: Float = -0.03, clear: Bool, fixed: Bool) async {
        root.name = "battlefield-armies"
        for side in [Side.white, .black] {
            let loaded = await BattlefieldModels.shared.soldier(side: side, prefix: prefix)
            let template: Entity
            if let loaded { template = loaded }
            else { template = await PrimitivePieceFactory().entity(for: Piece(kind: .pawn, side: side)) }
            removeInput(from: template)
            let clips = PieceClips.load(for: template)
            let positions = BattlefieldFormation.positions(for: side, human: human, groundY: groundY, fixed: fixed)
            for (index, point) in positions.enumerated() {
                var position = point
                if clear { position.z += side == .white ? 0.74 : -0.74 }
                // Keep the centre and flanking detachments. Cut 80 distant rigs.
                guard abs(position.x) < 15 else { continue }
                let heading = simd_quatf(angle: atan2(-position.x, -position.z) + (fixed ? 0 : Float.random(in: -0.10...0.10)),
                                         axis: [0, 1, 0])
                // Clones share mesh/texture resources, with an independent pose per soldier.
                let entity = template.clone(recursive: true)
                entity.name = "\(side == .white ? "pl" : "tk")-squad\(index / 20)-\(index % 20)"
                entity.position = position
                entity.orientation = heading
                if !fixed { entity.scale *= Float.random(in: 0.98...1.02) }
                if clear {
                    entity.scale *= 0.73
                    entity.components.set(OpacityComponent(opacity: 0.70))
                }
                setShadows(in: entity, enabled: simd_length(position) < 9)
                root.addChild(entity)
                let speed = Float.random(in: 0.85...1.15)
                let animation: AnimationPlaybackController?
                if !fixed, let idle = clips?.idle, let model = entity.children.first?.children.first {
                    animation = model.playAnimation(idle.animation.repeat(), startsPaused: !motionEnabled)
                    animation?.time = Double.random(in: 0..<idle.duration)
                } else { animation = nil }
                animation?.speed = speed
                soldiers.append(Soldier(entity: entity, side: side, position: position, heading: heading,
                                        phase: Float.random(in: 0...(2 * .pi)), animation: animation,
                                        clips: clips, speed: speed))
            }
        }
        #if DEBUG
        print("Battlefield armies: \(soldiers.filter { $0.side == .white }.count) PL + \(soldiers.filter { $0.side == .black }.count) TK; cheer clips in every rank")
        #endif
    }

    func cheer(side: Side, indefinitely: Bool = false) {
        if indefinitely {
            victoriousSide = side
            whiteCheer = 0
            blackCheer = 0
            whiteSway = 0
            blackSway = 0
            refreshClips()
            return
        }
        guard motionEnabled else { return }
        let started = (side == .white ? whiteCheer : blackCheer) == 0
        if side == .white { whiteCheer = 3 } else { blackCheer = 3 }
        if started { refreshClips(for: side) }
    }

    func sway(side: Side) {
        guard motionEnabled else { return }
        if side == .white { whiteSway = 0.7 } else { blackSway = 0.7 }
    }

    func standDown() {
        victoriousSide = nil
        whiteCheer = 0
        blackCheer = 0
        whiteSway = 0
        blackSway = 0
        refreshClips()
    }

    private func refreshClips(for side: Side? = nil) {
        for index in soldiers.indices {
            let soldier = soldiers[index]
            if let side, soldier.side != side { continue }
            soldier.animation?.stop()
            guard let clips = soldier.clips, let model = soldier.entity.children.first?.children.first else { continue }
            let cheering = soldier.side == victoriousSide || (soldier.side == .white ? whiteCheer : blackCheer) > 0
            let clip = cheering ? (clips.cheer ?? clips.idle) : clips.idle
            let animation = model.playAnimation(clip.animation.repeat(), startsPaused: !motionEnabled)
            animation.speed = soldier.speed
            animation.time = Double.random(in: 0..<clip.duration)
            soldiers[index].animation = animation
        }
    }

    func setMotionEnabled(_ enabled: Bool) {
        motionEnabled = enabled
        if !enabled {
            let cheering = whiteCheer > 0 || blackCheer > 0
            whiteCheer = 0
            blackCheer = 0
            if cheering { refreshClips() }
            whiteSway = 0
            blackSway = 0
        }
        for soldier in soldiers {
            if enabled { soldier.animation?.resume() }
            else {
                soldier.animation?.pause()
                soldier.animation?.speed = soldier.speed
                soldier.entity.position = soldier.position
                soldier.entity.orientation = soldier.heading
            }
        }
    }

    func update(deltaTime: TimeInterval) {
        guard motionEnabled else { return }
        let delta = Float(min(deltaTime, 0.1))
        guard victoriousSide != nil || whiteCheer > 0 || blackCheer > 0 || whiteSway > 0 || blackSway > 0 else { return }
        elapsed += delta
        let whiteActive = whiteSway > 0 || whiteCheer > 0 || victoriousSide == .white
        let blackActive = blackSway > 0 || blackCheer > 0 || victoriousSide == .black
        let wasWhite = whiteCheer > 0, wasBlack = blackCheer > 0
        whiteCheer = max(0, whiteCheer - delta)
        blackCheer = max(0, blackCheer - delta)
        whiteSway = max(0, whiteSway - delta)
        blackSway = max(0, blackSway - delta)
        if wasWhite && whiteCheer == 0 { refreshClips(for: .white) }
        if wasBlack && blackCheer == 0 { refreshClips(for: .black) }
        for soldier in soldiers {
            let boost: Float = soldier.side == victoriousSide ? 1 : (soldier.side == .white ? whiteCheer : blackCheer) / 3
            guard soldier.side == .white ? whiteActive : blackActive else { continue }
            if boost == 0, remainingForSide(soldier.side) == 0 {
                soldier.entity.position = soldier.position
                soldier.entity.orientation = soldier.heading
                continue
            }
            let sway = sin(elapsed * 1.3 + soldier.phase)
            let remaining = remainingForSide(soldier.side)
            let recoil = sin(remaining * 22) * remaining / 0.7
            soldier.entity.position = soldier.position + [recoil * 0.06, 0, 0]
            soldier.entity.orientation = soldier.heading * simd_quatf(angle: sway * (0.012 + boost * 0.025) + recoil * 0.08,
                                                                      axis: [0, 0, 1])
        }
    }

    private func remainingForSide(_ side: Side) -> Float { side == .white ? whiteSway : blackSway }

    private func removeInput(from entity: Entity) {
        entity.components.remove(InputTargetComponent.self)
        entity.components.remove(CollisionComponent.self)
        for child in entity.children { removeInput(from: child) }
    }

    private func setShadows(in entity: Entity, enabled: Bool) {
        if entity.components[ModelComponent.self] != nil {
            entity.components.set(DynamicLightShadowComponent(castsShadow: enabled))
        }
        for child in entity.children { setShadows(in: child, enabled: enabled) }
    }
}
