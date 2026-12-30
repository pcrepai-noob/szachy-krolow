import ChessCore
import Foundation
import GameFlow
import Observation
import RealityKit
import simd
import UIKit

/// Borrows the board's camera; the player's OrbitCamera is never changed.
@MainActor @Observable
final class CinematicDirector {
    private(set) var playback: MotionPlayback?
    private(set) var isControllingCamera = false
    private(set) var isVictoryTour = false
    private(set) var duelCaption: DuelCaption?
    @ObservationIgnored private weak var camera: PerspectiveCamera?
    @ObservationIgnored private var fogCamera: FogCamera?
    @ObservationIgnored private var savedPose: Pose?
    @ObservationIgnored private var dolly: (from: Pose, to: Pose, duration: TimeInterval, elapsed: TimeInterval)?
    @ObservationIgnored private var tourStart: Pose?
    @ObservationIgnored private var tourYaw: Float = 0
    @ObservationIgnored private var tourElapsed: TimeInterval = 0
    @ObservationIgnored private var motionEnabled = true
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var returnTask: Task<Void, Never>?
    @ObservationIgnored private var duelLights: [Entity] = []
    @ObservationIgnored private var duelMist: ModelEntity?
    @ObservationIgnored private var hidden: [Entity] = []
    @ObservationIgnored private var dimmed: [(Entity, OpacityComponent?)] = []
    @ObservationIgnored private var duelTarget: SIMD3<Float>?

    struct DuelCaption: Equatable {
        let attacker: Piece
        let victim: Piece
    }

    private struct Pose {
        var transform: Transform
        var fieldOfView: Float
        var focusDistance: Float?

        private var range: Float {
            focusDistance ?? transform.translation.y / max(0.1, transform.rotation.act([0, 0, 1]).y)
        }

        static func looking(at target: SIMD3<Float>, from position: SIMD3<Float>, fov: Float) -> Pose {
            let back = simd_normalize(position - target)
            let right = simd_normalize(simd_cross(SIMD3<Float>(0, 1, 0), back))
            let up = simd_cross(back, right)
            return Pose(transform: Transform(rotation: simd_quatf(simd_float3x3(columns: (right, up, back))),
                                             translation: position), fieldOfView: fov, focusDistance: simd_distance(position, target))
        }

        func interpolated(to other: Pose, fraction: Float) -> Pose {
            // A D camera looks down from well beyond the normal orbit. Interpolate
            // the span at the subject to avoid a zoom out on the way to a duel.
            if max(transform.translation.y, other.transform.translation.y) > OrbitCamera.distanceRange.upperBound {
                if fraction <= 0 { return self }
                if fraction >= 1 { return other }
                let a = range, b = other.range
                let from = transform.translation - transform.rotation.act([0, 0, a])
                let to = other.transform.translation - other.transform.rotation.act([0, 0, b])
                let rotation = simd_slerp(transform.rotation, other.transform.rotation, fraction)
                let distance = a * pow(b / a, fraction)
                let center = from + (to - from) * fraction
                let span = a * tan(fieldOfView * .pi / 360) * (1 - fraction)
                    + b * tan(other.fieldOfView * .pi / 360) * fraction
                return Pose(transform: Transform(rotation: rotation, translation: center + rotation.act([0, 0, distance])),
                            fieldOfView: atan(span / distance) * 360 / .pi, focusDistance: distance)
            }
            return Pose(transform: Transform(rotation: simd_slerp(transform.rotation, other.transform.rotation, fraction),
                                      translation: transform.translation + (other.transform.translation - transform.translation) * fraction),
                 fieldOfView: fieldOfView + (other.fieldOfView - fieldOfView) * fraction)
        }
    }

    func attach(camera: PerspectiveCamera, fogCamera: FogCamera) {
        self.camera = camera
        self.fogCamera = fogCamera
    }

    func play(_ run: MotionPlayback, from start: ContinuousClock.Instant) async {
        playback?.finish(.cancel)
        playback = run
        await run.play(from: start)
        if playback === run { playback = nil }
    }

    // Grunwald uses the cut and pose from the current GameFlow frame. Neither
    // the cut nor restoring the player's lens starts a separate transition.
    func apply(_ frame: GrunwaldMotion.Frame, plan: GrunwaldMotion, occluders: [Entity]) {
        guard let shot = frame.camera, motionEnabled, let camera else {
            if savedPose != nil, !isVictoryTour {
                #if DEBUG
                let closeup = self.camera?.camera.fieldOfViewInDegrees ?? 0
                #endif
                releaseCamera()
                #if DEBUG
                let board = self.camera?.camera.fieldOfViewInDegrees ?? 0
                print("START camera \(plan.move.uci) pace=\(plan.pace) closeup=\(closeup) board=\(board)")
                #endif
            }
            return
        }
        if savedPose == nil {
            savedPose = Pose(transform: camera.transform, fieldOfView: camera.camera.fieldOfViewInDegrees)
            isControllingCamera = true
            if let victim = plan.victimPiece {
                duelCaption = DuelCaption(attacker: plan.piece, victim: victim)
            }
            duelLight(on: true, at: plan.victimOrigin, side: shot.side, direction: plan.direction)
            for piece in occluders {
                dimmed.append((piece, piece.components[OpacityComponent.self]))
                piece.components.set(OpacityComponent(opacity: 0.06))
            }
            if plan.look != .oversized {
                // Some renderers return an empty depth buffer. Keep a little
                // atmosphere behind the actors even without the depth blur.
                var air = UnlitMaterial(color: UIColor(red: 0.62, green: 0.68, blue: 0.72, alpha: 1))
                air.blending = .transparent(opacity: .init(floatLiteral: 0.19))
                air.writesDepth = false
                let mist = ModelEntity(mesh: .generatePlane(width: 20, height: 36), materials: [air])
                mist.components.set(DynamicLightShadowComponent(castsShadow: false))
                camera.parent?.addChild(mist)
                duelMist = mist
            }
        }
        fogCamera?.duelDistance = simd_distance(shot.eye, shot.target)
        apply(.looking(at: shot.target, from: shot.eye, fov: shot.fov))
        duelMist?.orientation = camera.orientation
        duelMist?.position = shot.target - camera.orientation.act([0, 0, 1.8])
    }

    // Original transitions for the other chapters.
    func beginCapture(attacker: SIMD3<Float>, victim: SIMD3<Float>, duration: TimeInterval,
                      caption: DuelCaption, others: [Entity] = []) async {
        guard motionEnabled, !isControllingCamera, !Task.isCancelled, let camera else { return }
        savedPose = Pose(transform: camera.transform, fieldOfView: camera.camera.fieldOfViewInDegrees)
        duelCaption = caption
        isControllingCamera = true
        let token = generation
        let direction = simd_normalize(victim - attacker)
        // Side-on two-shot with room around the fighters. Never shoot along the fight line,
        // where the attacker walls off the victim.
        let center = victim - direction * 0.275
        // On the attacker's weapon (right) side, so the strike is seen, not his back and cape;
        // the other side only where the camera would leave the plaza for the armies.
        var side = SIMD3<Float>(-direction.z, 0, direction.x)
        let distance: Float = 2.45
        let probe = center + side * distance
        if max(abs(probe.x), abs(probe.z)) > 5.0 { side = -side }
        let target = SIMD3<Float>(center.x, 0.62, center.z)
        let position = SIMD3<Float>(center.x, 1.25, center.z) + side * distance - direction * 0.2
        let shot = Pose.looking(at: target, from: position, fov: 42)
        duelTarget = target
        hideOccluders(others, camera: position, target: target)
        duelLight(on: true, at: victim, side: side, direction: direction)
        fogCamera?.haze = 0
        await transition(to: shot, duration: 0.72, token: token)
        guard token == generation else { return }
        guard motionEnabled, !Task.isCancelled else { reset(); return }
        var closer = shot
        closer.transform.translation += simd_normalize(target - position) * 0.1
        dolly = (shot, closer, duration, 0)
    }

    /// Board pieces standing in the line of sight or right next to the camera are hidden for the duel.
    private func hideOccluders(_ others: [Entity], camera: SIMD3<Float>, target: SIMD3<Float>) {
        let a = SIMD2<Float>(camera.x, camera.z), b = SIMD2<Float>(target.x, target.z)
        for entity in others where entity.isEnabled {
            let p = SIMD2<Float>(entity.position.x, entity.position.z)
            let t = simd_clamp(simd_dot(p - a, b - a) / simd_length_squared(b - a), 0, 1)
            if simd_distance(p, a + (b - a) * t) < 0.6 || simd_distance(p, a) < 1.0 {
                entity.isEnabled = false
                hidden.append(entity)
            }
        }
    }

    private func showOccluders() {
        hidden.forEach { $0.isEnabled = true }
        hidden = []
        for (piece, original) in dimmed {
            if let original { piece.components.set(original) }
            else { piece.components.remove(OpacityComponent.self) }
        }
        dimmed.removeAll()
    }

    func endCapture() async {
        guard isControllingCamera, !isVictoryTour else { return }
        let token = generation
        // Every exit releases the HUD and camera, including cancellation during the return.
        // A reset/new shot changes generation and owns its own cleanup.
        defer { if token == generation { reset() } }
        guard let savedPose, motionEnabled, !Task.isCancelled else { return }
        dolly = nil
        duelLight(on: false)
        showOccluders()
        fogCamera?.haze = 1
        // Rise above the fighters first: flying straight back would pass through the pieces.
        if let camera, let duelTarget {
            let lifted = Pose.looking(at: duelTarget, from: camera.position + [0, 2.2, 0]
                                      + simd_normalize(camera.position - duelTarget) * 0.8,
                                      fov: camera.camera.fieldOfViewInDegrees)
            await transition(to: lifted, duration: 0.35, token: token)
            guard token == generation else { return }
        }
        await transition(to: savedPose, duration: 0.72, token: token)
    }

    func startVictoryTour() {
        guard motionEnabled, !isControllingCamera, let camera else { return }
        duelCaption = nil
        let pose = Pose(transform: camera.transform, fieldOfView: camera.camera.fieldOfViewInDegrees)
        savedPose = pose
        tourStart = pose
        tourYaw = atan2(camera.position.x, camera.position.z)
        tourElapsed = 0
        isControllingCamera = true
        isVictoryTour = true
    }

    /// Called on touch-down anywhere on the game screen, including its overlays.
    @discardableResult
    func interruptVictoryTour() -> Bool {
        guard isVictoryTour else { return false }
        isVictoryTour = false
        tourStart = nil
        returnTask = Task { [weak self] in
            await self?.endCapture()
        }
        return true
    }

    func setMotionEnabled(_ enabled: Bool) {
        motionEnabled = enabled
        // A tour can pause in the background. Interrupted duels return to the player.
        if !enabled, isControllingCamera, !isVictoryTour { reset() }
    }

    func update(deltaTime: TimeInterval) {
        playback?.update()
        guard motionEnabled else { return }
        let delta = min(deltaTime, 0.1)
        if var movement = dolly {
            movement.elapsed = min(movement.duration, movement.elapsed + delta)
            apply(movement.from.interpolated(to: movement.to, fraction: Float(movement.elapsed / movement.duration)))
            dolly = movement
        } else if isVictoryTour, let tourStart {
            tourElapsed += delta
            let orbit = OrbitCamera(yaw: tourYaw + Float(tourElapsed / 24) * 2 * .pi, pitch: 0.45, distance: 10)
            let pose = Pose.looking(at: orbit.target, from: orbit.position, fov: 68)
            let fraction = Float(min(tourElapsed, 1))
            apply(tourStart.interpolated(to: pose, fraction: easeInOut(fraction)))
        }
    }

    func reset() {
        playback?.finish(.cancel)
        playback = nil
        releaseCamera()
    }

    private func releaseCamera() {
        duelCaption = nil
        duelLight(on: false)
        showOccluders()
        fogCamera?.haze = 1
        fogCamera?.duelDistance = 0
        duelMist?.removeFromParent()
        duelMist = nil
        duelTarget = nil
        generation += 1
        returnTask?.cancel()
        returnTask = nil
        if let savedPose { apply(savedPose) }
        savedPose = nil
        dolly = nil
        tourStart = nil
        isVictoryTour = false
        isControllingCamera = false
    }

    func detach() {
        reset()
        camera = nil
        fogCamera = nil
    }

    private func transition(to destination: Pose, duration: TimeInterval, token: Int) async {
        guard let camera else { return }
        let start = Pose(transform: camera.transform, fieldOfView: camera.camera.fieldOfViewInDegrees,
                         focusDistance: camera.position.y < 5 ? duelTarget.map { simd_distance(camera.position, $0) } : nil)
        let clock = ContinuousClock()
        let began = clock.now
        while token == generation, motionEnabled, !Task.isCancelled {
            let elapsed = began.duration(to: clock.now).components
            let seconds = Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
            let fraction = Float(min(seconds / duration, 1))
            apply(start.interpolated(to: destination, fraction: easeInOut(fraction)))
            if fraction >= 1 { return }
            try? await Task.sleep(for: .milliseconds(16))
        }
    }

    /// Warm key light from the camera side and a cool rim from behind the victim, only for the duel:
    /// the fighters otherwise sit in the flat overcast light and melt into the grey army behind.
    private func duelLight(on: Bool, at victim: SIMD3<Float> = .zero, side: SIMD3<Float> = .zero,
                           direction: SIMD3<Float> = .zero) {
        duelLights.forEach { $0.removeFromParent() }
        duelLights = []
        guard on, let root = camera?.parent else { return }
        let key = SpotLight()
        key.light.color = UIColor(red: 1, green: 0.86, blue: 0.70, alpha: 1)
        key.light.intensity = 7_500
        key.light.innerAngleInDegrees = 30
        key.light.outerAngleInDegrees = 55
        key.light.attenuationRadius = 9
        key.look(at: victim + [0, 1.2, 0], from: victim + side * 2.2 - direction * 1.2 + [0, 2.0, 0], relativeTo: nil)
        let rim = SpotLight()
        rim.light.color = UIColor(red: 0.75, green: 0.85, blue: 1, alpha: 1)
        rim.light.intensity = 5_000
        rim.light.innerAngleInDegrees = 25
        rim.light.outerAngleInDegrees = 50
        rim.light.attenuationRadius = 9
        rim.look(at: victim + [0, 1.4, 0], from: victim + direction * 2.0 - side * 0.8 + [0, 1.8, 0], relativeTo: nil)
        for light in [key, rim] { root.addChild(light) }
        duelLights = [key, rim]
    }

    private func easeInOut(_ fraction: Float) -> Float { fraction * fraction * (3 - 2 * fraction) }

    private func apply(_ pose: Pose) {
        guard let camera else { return }
        camera.transform = pose.transform
        camera.camera.fieldOfViewInDegrees = pose.fieldOfView
        fogCamera?.matrix = camera.transformMatrix(relativeTo: nil)
    }
}
