import ChessCore
import Foundation
import GameFlow
import RealityKit

@MainActor
final class PieceAnimator {
    private var loops: [ObjectIdentifier: AnimationPlaybackController] = [:]
    private var heldPoses: Set<ObjectIdentifier> = []
    private var motionEnabled = true
    private var dustTail: MotionEffects?

    func updateDust() {
        if let dustTail, !dustTail.updateDust() { self.dustTail = nil }
    }

    func playback(_ plan: GrunwaldMotion, entity: Entity, victim: Entity?, guardPiece: Entity?,
                  occluders: [Entity], sun: SIMD3<Float>, marks: FieldMarks, pair: ArenaPair?, cinematic: CinematicDirector,
                  cameraCut: @escaping (Bool) -> Void,
                  emit: @escaping (MotionEvent) -> Void) -> MotionPlayback {
        dustTail?.remove()
        dustTail = nil
        let moving = [entity, guardPiece].compactMap { $0 }
        for piece in moving { stopLoop(on: piece) }
        if let victim { stopLoop(on: victim) }
        let home = entity.transform
        let defender = victim?.transform
        let arena = plan.look == .oversized && !plan.reduced
        let defeated = victim?.children.first
        let victimRest = defeated?.position
        let victimModel = defeated?.children.first
        let victimClips = arena ? victim.flatMap { PieceClips.load(for: $0) } : nil
        let guardHome = guardPiece?.transform
        let body = entity.children.first
        let rest = body?.transform
        let model = body?.children.first
        let clips = PieceClips.load(for: entity)
        let restore = model.map { restPose(of: $0) }
        let guardClips = guardPiece.flatMap { PieceClips.load(for: $0) }
        let guardModel = guardPiece?.children.first?.children.first
        let restoreGuard = guardModel.map { restPose(of: $0) }
        let effects = MotionEffects(plan: plan, entity: entity, victim: victim, sun: sun, marks: marks)
        let heading = simd_quatf(angle: atan2(plan.direction.x, plan.direction.z), axis: [0, 1, 0])
        let opposing = simd_quatf(angle: .pi, axis: [0, 1, 0]) * heading
        // An idle base layer keeps the pose continuous through attack, recovery and step.
        var idle: AnimationPlaybackController?
        var victimIdle: AnimationPlaybackController?
        var dying: AnimationPlaybackController?
        if arena, let clips {
            idle = model?.playAnimation(clips.idle.animation, startsPaused: true)
        }
        if let victimClips {
            victimIdle = victimModel?.playAnimation(victimClips.idle.animation, startsPaused: true)
        }
        var attacking = false
        var animation: AnimationPlaybackController?
        var jumping: AnimationPlaybackController?
        var guardWalk: AnimationPlaybackController?
        let run = MotionPlayback(plan, emit: emit) { [self] sample in
            let frame = pair?.moving(sample) ?? sample
            let wasClose = cinematic.isControllingCamera
            cinematic.apply(frame, plan: plan, occluders: occluders)
            if wasClose != cinematic.isControllingCamera { cameraCut(cinematic.isControllingCamera) }
            if frame.finished {
                idle?.stop()
                victimIdle?.stop()
                dying?.stop()
                animation?.stop()
                jumping?.stop()
                guardWalk?.stop()
                restore?()
                restoreGuard?()
                if let rest { body?.transform = rest }
                entity.transform = home
                entity.position = frame.position
                if let facing = frame.knightFacing { entity.orientation = facing }
                if let guardHome, let square = frame.rookPosition {
                    guardPiece?.transform = guardHome
                    guardPiece?.position = square
                }
                victim?.removeFromParent()
                if cinematic.playback?.end == .completed, effects.finishWithDust() {
                    dustTail = effects
                } else { effects.remove() }
                for piece in moving { startIdle(on: piece) }
                return
            }
            entity.position = frame.foot
            entity.orientation = frame.knightFacing ?? simd_slerp(home.rotation, heading, frame.facing)
            if let rest, let body {
                let tilt = simd_quatf(angle: frame.tilt.y, axis: [0, 1, 0])
                    * simd_quatf(angle: frame.tilt.x, axis: [1, 0, 0])
                    * simd_quatf(angle: frame.tilt.z, axis: [0, 0, 1])
                let compression = SIMD3<Float>(1, frame.compression, 1)
                // Rotate around the soles, not the USD origin. Add the lunge
                // outside the skeleton even when the attack track is active.
                body.scale = rest.scale * compression
                body.orientation = tilt * rest.rotation
                body.position = tilt.act(rest.translation * compression)
                    + entity.orientation.inverse.act(frame.position - frame.foot) + [0, frame.clearance, 0]
                    + frame.clipOffset
            }
            if let victim, let defender {
                victim.position = frame.victim
                victim.orientation = simd_slerp(defender.rotation, opposing, frame.victimFacing)
                victim.isEnabled = frame.victimVisible
                if let fraction = frame.deathFraction, let death = victimClips?.death {
                    if dying == nil {
                        dying = victimModel?.playAnimation(death.animation, blendLayerOffset: 1, startsPaused: true)
                    }
                    dying?.time = death.duration * Double(fraction)
                    dying?.blendFactor = frame.deathWeight
                    victim.orientation = simd_quatf(angle: frame.fallYaw, axis: [0, 1, 0]) * opposing
                    if let victimRest { defeated?.position = victimRest + frame.deathOffset }
                }
            }
            if let guardPiece, let guardHome, let position = frame.rookPosition {
                let delta = position - guardHome.translation
                guardPiece.position = position
                if simd_length_squared(delta) > 0 {
                    guardPiece.orientation = simd_quatf(angle: atan2(delta.x, delta.z), axis: [0, 1, 0])
                }
                if let cycle = frame.rookCycle ?? frame.walkCycle, let walk = guardClips?.walk {
                    if guardWalk == nil { guardWalk = guardModel?.playAnimation(walk.animation, startsPaused: true) }
                    guardWalk?.time = Double(cycle.truncatingRemainder(dividingBy: 1)) * walk.duration
                }
            }
            if let model, let clips {
                if let phase = frame.jumpFraction, let jump = clips.jump {
                    if jumping == nil {
                        jumping = model.playAnimation(jump.animation, blendLayerOffset: 1, startsPaused: true)
                    }
                    jumping?.time = Double(phase) * jump.duration
                } else if let controller = jumping {
                    controller.stop()
                    jumping = nil
                }
                let attack = frame.attackTime != nil
                if attacking != attack || (!attack && frame.walkCycle == nil) {
                    animation?.stop()
                    animation = nil
                    attacking = attack
                }
                if let time = frame.attackTime {
                    if animation == nil {
                        animation = model.playAnimation(clips.attack.animation, blendLayerOffset: arena ? 2 : 0, startsPaused: true)
                    }
                    animation?.time = time
                } else if let cycle = frame.walkCycle {
                    if animation == nil {
                        animation = model.playAnimation(clips.walk.animation, blendLayerOffset: arena ? 1 : 0, startsPaused: true)
                    }
                    animation?.time = Double(cycle.truncatingRemainder(dividingBy: 1)) * clips.walk.duration
                }
                if arena { animation?.blendFactor = frame.clipWeight }
            }
            effects.show(frame)
        }
        return run
    }

    func startIdle(on entity: Entity, fixed: Bool = false) {
        stopLoop(on: entity)
        guard let clips = PieceClips.load(for: entity),
              let model = entity.children.first?.children.first else { return }
        let idle = model.playAnimation(clips.idle.animation.repeat(), startsPaused: fixed || !motionEnabled)
        idle.time = fixed ? 0 : Double.random(in: 0..<clips.idle.duration)
        if fixed { heldPoses.insert(ObjectIdentifier(entity)) }
        loops[ObjectIdentifier(entity)] = idle
    }

    func stopLoop(on entity: Entity) {
        heldPoses.remove(ObjectIdentifier(entity))
        loops.removeValue(forKey: ObjectIdentifier(entity))?.stop()
    }

    func setMotionEnabled(_ enabled: Bool) {
        motionEnabled = enabled
        if !enabled { dustTail?.remove(); dustTail = nil }
        for (id, loop) in loops {
            if enabled, !heldPoses.contains(id) { loop.resume() } else { loop.pause() }
        }
    }

    func perform(_ plan: MovePlan, entity: Entity, from: Square, to: Square, castlingGuard: Bool = false) async {
        stopLoop(on: entity)
        var destination = entity.transform
        destination.translation = SquareMapping.world(to)
        defer {
            stopLoop(on: entity)
            entity.stopAllAnimations()
            entity.transform = destination
            startIdle(on: entity)
        }

        // Walking pieces have a board root, normalization container, then the untouched USDZ root.
        let clips = PieceClips.load(for: entity)
        guard motionEnabled, plan.duration > 0, !Task.isCancelled, plan.style != .slide,
              let model = entity.children.first?.children.first,
              let walk = clips?.walk else {
            if castlingGuard, motionEnabled, plan.duration > 0, !Task.isCancelled {
                await circleKing(entity, arriving: destination, rank: from.rank, duration: plan.duration)
            } else if plan.style == .slide, motionEnabled, plan.duration > 0, !Task.isCancelled {
                let horse = entity.name.contains("knight_")
                let flight = horse ? plan.duration * 0.8 : plan.duration
                await jump(entity, to: destination, duration: flight, amplitude: horse ? 1 : 0.15)
                if horse { await land(entity, at: destination, duration: plan.duration - flight) }
            } else {
                await move(entity, to: destination, duration: plan.duration, timing: .easeInOut)
            }
            return
        }

        let restorePose = restPose(of: model)
        defer { restorePose() }
        let direction = SquareMapping.world(to) - SquareMapping.world(from)
        let heading = simd_quatf(angle: atan2(direction.x, direction.z), axis: [0, 1, 0])
        if plan.style == .jump { destination.rotation = heading }
        var facingMove = entity.transform
        facingMove.rotation = heading
        await move(entity, to: facingMove, duration: 0.15, timing: .easeInOut)
        guard !Task.isCancelled else { return }

        let walking = model.playAnimation(walk.animation.repeat(), startsPaused: !motionEnabled)
        loops[ObjectIdentifier(entity)] = walking
        // Fit each asset's own gait to the distance travelled.
        walking.speed = MotionTiming.walkSpeed(entity.name, seconds: walk.duration, travel: plan.duration,
                                               distance: simd_length(direction))
        var arrival = destination
        arrival.rotation = heading
        if castlingGuard {
            await circleKing(entity, arriving: arrival, rank: from.rank, duration: plan.duration)
        } else if plan.style == .jump {
            await jump(entity, to: arrival, duration: plan.duration)
        } else {
            await move(entity, to: arrival, duration: plan.duration, timing: .linear)
        }
        stopLoop(on: entity)
        model.stopAllAnimations()
        restorePose()
        if plan.style == .jump { await land(entity, at: arrival) }
        await move(entity, to: destination, duration: 0.15, timing: .easeInOut)
    }

    // The five other chapters keep their original clips, timing and fall.
    func captureLegacy(_ plan: CapturePlan, entity: Entity, victim: Entity, to: Square, jumping: Bool,
                       onImpact: @MainActor () -> Void, onFall: @MainActor () -> Void) async {
        stopLoop(on: entity)
        stopLoop(on: victim)
        let model = entity.children.first?.children.first
        let restorePose = model.map { restPose(of: $0) }
        var destination = entity.transform
        destination.translation = SquareMapping.world(to)
        defer {
            stopLoop(on: victim)
            victim.stopAllAnimations()
            victim.removeFromParent()
            stopLoop(on: entity)
            entity.stopAllAnimations()
            restorePose?()
            entity.transform = destination
            startIdle(on: entity)
        }
        guard motionEnabled, !Task.isCancelled else { return }

        let direction = simd_normalize(victim.position - entity.position)
        if jumping { destination.rotation = simd_quatf(angle: atan2(direction.x, direction.z), axis: [0, 1, 0]) }
        var stance = entity.transform
        stance.translation = victim.position - direction * 0.55
        stance.rotation = simd_quatf(angle: atan2(direction.x, direction.z), axis: [0, 1, 0])
        await captureWalk(entity, to: stance, duration: plan.approachDuration, jumping: jumping)
        guard motionEnabled, !Task.isCancelled else { return }

        var facing = victim.transform
        facing.rotation = simd_quatf(angle: atan2(-direction.x, -direction.z), axis: [0, 1, 0])
        await move(victim, to: facing, duration: plan.turnDuration, timing: .easeInOut)
        guard motionEnabled, !Task.isCancelled else { return }

        let clips = PieceClips.load(for: entity)
        let attack: AnimationPlaybackController?
        let timing = MotionTiming.attack(contact: clips?.attackImpactTime ?? 0,
                                         windup: plan.windupDuration + plan.slowWindupDuration * plan.slowMotionRate)
        let attackSpeed = Float(timing.speed)
        if let clips, let model {
            attack = model.playAnimation(clips.attack.animation)
            attack?.time = timing.offset
            attack?.speed = attackSpeed
            loops[ObjectIdentifier(entity)] = attack
        } else { attack = nil }
        await wait(plan.windupDuration)
        guard motionEnabled, !Task.isCancelled else { return }
        attack?.speed = attackSpeed * Float(plan.slowMotionRate)
        if attack != nil {
            await wait(plan.slowWindupDuration)
        } else {
            // Unanimated towers lunge at the same fight time.
            await wait(plan.slowWindupDuration / 2)
            var lunge = stance
            lunge.translation += direction * 0.16
            await move(entity, to: lunge, duration: plan.slowWindupDuration / 2, timing: .easeIn)
        }
        guard motionEnabled, !Task.isCancelled else { return }
        onImpact()
        if attack == nil {
            entity.move(to: stance, relativeTo: entity.parent, duration: plan.slowWindupDuration / 2,
                        timingFunction: .easeOut)
        }

        var fallen = victim.transform
        fallen.translation += direction * 0.15
        let dying: AnimationPlaybackController?
        let fallTime = plan.slowFallDuration * plan.slowMotionRate + plan.normalFallDuration
        let death = PieceClips.load(for: victim)?.death
        let deathSpeed = Float((death?.duration ?? 0) / fallTime)
        if let death,
           let victimModel = victim.children.first?.children.first {
            dying = victimModel.playAnimation(death.animation)
            dying?.speed = deathSpeed * Float(plan.slowMotionRate)
            loops[ObjectIdentifier(victim)] = dying
        } else {
            dying = nil
            let axis = simd_cross(SIMD3<Float>(0, 1, 0), direction)
            fallen.rotation = simd_quatf(angle: 85 * .pi / 180, axis: axis) * fallen.rotation
        }
        // Split root motion at exactly the same fight time as the skeletal playback.
        let slowFallFraction = Float(plan.slowFallDuration * plan.slowMotionRate / fallTime)
        var slowFall = victim.transform
        slowFall.translation += (fallen.translation - slowFall.translation) * slowFallFraction
        slowFall.rotation = simd_slerp(slowFall.rotation, fallen.rotation, slowFallFraction)
        await move(victim, to: slowFall, duration: plan.slowFallDuration, timing: .linear)
        guard motionEnabled, !Task.isCancelled else { return }
        attack?.speed = attackSpeed
        dying?.speed = deathSpeed
        await move(victim, to: fallen, duration: plan.normalFallDuration, timing: .linear)
        // Hold this asset's last death frame throughout the fade.
        dying?.pause()
        if let death { dying?.time = death.duration }
        heldPoses.insert(ObjectIdentifier(victim))
        guard motionEnabled, !Task.isCancelled else { return }
        onFall()
        stopLoop(on: entity)
        entity.stopAllAnimations()
        restorePose?()
        entity.transform = stance
        startIdle(on: entity)
        await wait(plan.holdDuration)
        guard motionEnabled, !Task.isCancelled else { return }

        victim.components.set(OpacityComponent(opacity: 1))
        if let fade = try? AnimationResource.generate(with: FromToByAnimation<Float>(
            from: 1, to: 0, duration: plan.fadeDuration, timing: .easeIn,
            bindTarget: .opacity, fillMode: .forwards)) {
            victim.playAnimation(fade)
        }
        var sunken = fallen
        sunken.translation.y -= 0.2
        await move(victim, to: sunken, duration: plan.fadeDuration, timing: .easeIn)
        victim.components.set(OpacityComponent(opacity: 0))
        stopLoop(on: victim)
        victim.removeFromParent()
        await captureWalk(entity, to: destination, duration: plan.advanceDuration)
    }

    func kneelKing(_ entity: Entity, reducedMotion: Bool, waitForEnd: Bool = true) async {
        stopLoop(on: entity)
        entity.stopAllAnimations()
        guard let kneel = PieceClips.load(for: entity)?.kneel,
              let model = entity.children.first?.children.first else { return }
        let animation = model.playAnimation(kneel.animation, startsPaused: reducedMotion || !motionEnabled)
        loops[ObjectIdentifier(entity)] = animation
        if !waitForEnd && !reducedMotion { return }
        if !reducedMotion { await wait(kneel.duration) }
        animation.pause()
        animation.time = kneel.duration
        heldPoses.insert(ObjectIdentifier(entity))
    }

    func startCheer(on entity: Entity) {
        stopLoop(on: entity)
        guard let cheer = PieceClips.load(for: entity)?.cheer,
              let model = entity.children.first?.children.first else { return }
        loops[ObjectIdentifier(entity)] = model.playAnimation(cheer.animation.repeat(), startsPaused: !motionEnabled)
    }

    func face(_ entity: Entity, toward target: SIMD3<Float>, reducedMotion: Bool) async {
        let direction = target - entity.position
        guard simd_length_squared(direction) > 0.001 else { return }
        var facing = entity.transform
        facing.rotation = simd_quatf(angle: atan2(direction.x, direction.z), axis: [0, 1, 0])
        await move(entity, to: facing, duration: reducedMotion ? 0 : 0.3, timing: .easeInOut)
    }

    private func captureWalk(_ entity: Entity, to destination: Transform, duration: TimeInterval, jumping: Bool = false) async {
        stopLoop(on: entity)
        let model = entity.children.first?.children.first
        let restorePose = model.map { restPose(of: $0) }
        defer {
            stopLoop(on: entity)
            model?.stopAllAnimations()
            restorePose?()
            entity.transform = destination
        }
        let direction = destination.translation - entity.position
        var arrival = destination
        arrival.rotation = simd_quatf(angle: atan2(direction.x, direction.z), axis: [0, 1, 0])
        entity.orientation = arrival.rotation
        let travelDuration = jumping ? duration * 0.75 : duration
        let clips = PieceClips.load(for: entity)
        if motionEnabled, !Task.isCancelled, let model,
           let walk = clips?.walk {
            let walking = model.playAnimation(walk.animation.repeat())
            walking.speed = MotionTiming.walkSpeed(entity.name, seconds: walk.duration, travel: travelDuration,
                                                   distance: simd_length(direction))
            loops[ObjectIdentifier(entity)] = walking
        }
        if jumping {
            await jump(entity, to: arrival, duration: travelDuration)
            stopLoop(on: entity)
            model?.stopAllAnimations()
            restorePose?()
            await land(entity, at: arrival, duration: duration - travelDuration)
        } else {
            await move(entity, to: arrival, duration: duration, timing: .linear)
        }
    }

    private func circleKing(_ entity: Entity, arriving target: Transform, rank: Int,
                            duration: TimeInterval) async {
        let start = entity.transform
        let delta = target.translation - start.translation
        let frames = (0...48).map { index -> Transform in
            let t = Float(index) / 48
            var frame = target
            frame.translation = start.translation + delta * MovePlan.castlingFileProgress(t)
            frame.translation.z += MovePlan.castlingOffset(rank: rank, progress: t)
            return frame
        }
        if let path = try? AnimationResource.generate(with: SampledAnimation(frames: frames,
            frameInterval: Float(duration / 48), bindTarget: .transform, fillMode: .forwards)) {
            entity.playAnimation(path)
            await wait(duration)
            entity.stopAllAnimations(recursive: false)
        } else {
            for frame in [frames[12], frames[24], frames[36], target] {
                await move(entity, to: frame, duration: duration / 4, timing: .linear)
            }
        }
        entity.transform = target
    }

    private func jump(_ entity: Entity, to destination: Transform, duration: TimeInterval, amplitude: Float = 1) async {
        guard motionEnabled, duration > 0, !Task.isCancelled else {
            entity.transform = destination
            return
        }
        let start = entity.transform
        let frames = (0...48).map { index -> Transform in
            let fraction = Float(index) / 48
            var frame = destination
            frame.translation = start.translation + (destination.translation - start.translation) * fraction
            frame.translation.y += amplitude * MotionTiming.lift(fraction)
            return frame
        }
        if let flight = try? AnimationResource.generate(with: SampledAnimation(frames: frames,
            frameInterval: Float(duration / 48), bindTarget: .transform, fillMode: .forwards)) {
            entity.playAnimation(flight)
            await wait(duration)
            entity.stopAllAnimations(recursive: false)
            entity.transform = destination
        } else {
            await move(entity, to: destination, duration: duration, timing: .linear)
        }
    }

    private func land(_ entity: Entity, at destination: Transform, duration: TimeInterval = 0.24) async {
        var crouch = destination
        crouch.scale *= [1.012, 0.96, 1.012]
        await move(entity, to: crouch, duration: duration * 5 / 12, timing: .easeOut)
        await move(entity, to: destination, duration: duration * 7 / 12, timing: .easeInOut)
    }

    private func wait(_ duration: TimeInterval) async {
        guard motionEnabled, !Task.isCancelled else { return }
        try? await Task.sleep(for: .seconds(duration))
    }

    private func move(_ entity: Entity, to transform: Transform, duration: TimeInterval,
                      timing: AnimationTimingFunction) async {
        if motionEnabled, duration > 0, !Task.isCancelled {
            entity.move(to: transform, relativeTo: entity.parent, duration: duration, timingFunction: timing)
            try? await Task.sleep(for: .seconds(duration))
            entity.stopAllAnimations(recursive: false)
        }
        entity.transform = transform
    }

    private func restPose(of entity: Entity) -> @MainActor () -> Void {
        let transform = entity.transform
        let skeletalPoses = entity.components[SkeletalPosesComponent.self]
        let model = entity as? ModelEntity
        let joints = model?.jointTransforms
        let children = entity.children.map { restPose(of: $0) }
        return {
            entity.transform = transform
            if let skeletalPoses { entity.components.set(skeletalPoses) }
            if let joints, !joints.isEmpty { model?.jointTransforms = joints }
            for restore in children { restore() }
        }
    }
}
