import Foundation
import ChessCore
import GameFlow
import RealityKit
import simd

/// Player-controlled view: drag orbits around the focus, pinch zooms toward a board point.
/// The overhead view is centred. The angled view looks a little beyond the centre.
struct OrbitCamera: Equatable {
    var yaw: Float
    var pitch: Float
    var distance: Float
    var focus: SIMD3<Float>

    static let pitchRange: ClosedRange<Float> = 0.22...(.pi / 2)
    static let distanceRange: ClosedRange<Float> = 1.6...29
    static let initialDistance: Float = 23

    init(yaw: Float, pitch: Float, distance: Float, focus: SIMD3<Float>? = nil, look: GrunwaldLook = .original) {
        self.yaw = yaw
        self.pitch = pitch
        self.distance = distance.clamped(to: Self.distanceRange)
        let point = focus ?? look.initialFocus(yaw: yaw)
        self.focus = [point.x.clamped(to: -4.5...4.5), 0, point.z.clamped(to: -4.5...4.5)]
        self.pitch = pitch.clamped(to: allowedPitchRange)
    }

    static func initial(human: Side, look: GrunwaldLook = .original, angled: Bool = false) -> OrbitCamera {
        let yaw: Float = human == .white ? 0 : .pi
        let view = look.startingView(yaw: yaw, angled: angled)
        return OrbitCamera(yaw: yaw, pitch: view.pitch, distance: look.orbitDistance, focus: view.focus)
    }

    static func panorama(human: Side) -> OrbitCamera {
        OrbitCamera(yaw: human == .white ? 0.10 : .pi + 0.10, pitch: GrunwaldLook.panoramaPitch, distance: 28.5,
                    focus: [0, 0, human == .white ? -3.2 : 3.2])
    }

    var target: SIMD3<Float> { focus }

    var allowedPitchRange: ClosedRange<Float> {
        (distance < 4 ? 0.12 : Self.pitchRange.lowerBound)...Self.pitchRange.upperBound
    }

    /// Evaluated from the pinch's starting pose, so magnification never accumulates between updates.
    func zoomed(to distance: Float, toward point: SIMD3<Float>, defaultFocus: SIMD3<Float>) -> OrbitCamera {
        let nextDistance = distance.clamped(to: Self.distanceRange)
        var nextFocus = focus
        if nextDistance < self.distance {
            let t = ((self.distance - nextDistance) / (self.distance - Self.distanceRange.lowerBound)).clamped(to: 0...1)
            nextFocus += (point - focus) * t
        } else if nextDistance > self.distance {
            let t: Float = self.distance < Self.initialDistance
                ? ((nextDistance - self.distance) / (Self.initialDistance - self.distance)).clamped(to: 0...1) : 1
            nextFocus += (defaultFocus - focus) * t
        }
        return OrbitCamera(yaw: yaw, pitch: pitch, distance: nextDistance, focus: nextFocus)
    }

    var position: SIMD3<Float> {
        target + distance * SIMD3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
    }

    struct Flight {
        let start: OrbitCamera
        let end: OrbitCamera
        var elapsed: TimeInterval = 0
        private let duration: TimeInterval = 0.85
        var finished: Bool { elapsed >= duration }
        var current: OrbitCamera {
            if finished { return end }
            let t = Float(elapsed / duration)
            let f = t * t * (3 - 2 * t)
            let turn = atan2(sin(end.yaw - start.yaw), cos(end.yaw - start.yaw))
            return OrbitCamera(yaw: start.yaw + turn * f,
                               pitch: start.pitch + (end.pitch - start.pitch) * f,
                               distance: start.distance + (end.distance - start.distance) * f,
                               focus: start.focus + (end.focus - start.focus) * f)
        }
    }

    @MainActor @discardableResult
    func apply(to camera: PerspectiveCamera, look: GrunwaldLook = .original, board: Position? = nil) -> Float {
        let lens = look.lens(orbit: distance, pitch: pitch, yaw: yaw, position: board)
        let shift = SIMD3<Float>(lens.offsetX, 0, 0)
        let rotation = BoardProjection.rotation(yaw: yaw, pitch: pitch)
        if look.usesBoardLens {
            camera.camera.near = lens.distance > 30 ? 0.25 : 0.02
            camera.camera.far = 500
        }
        camera.camera.fieldOfViewInDegrees = lens.fov
        camera.setPosition(target + shift + rotation.act([0, 0, lens.distance]), relativeTo: nil)
        camera.setOrientation(rotation, relativeTo: nil)
        return lens.board
    }
}

/// Camera-to-world matrix shared with the fog post-process, which runs off the main thread.
final class FogCamera: @unchecked Sendable {
    private let lock = NSLock()
    private var value: simd_float4x4

    init(_ matrix: simd_float4x4) { value = matrix }

    var matrix: simd_float4x4 {
        get { lock.withLock { value } }
        set { lock.withLock { value = newValue } }
    }

    private var hazeValue: Float = 1
    /// Other chapters still disable haze for duels. Grunwald keeps the pair in focus.
    var haze: Float {
        get { lock.withLock { hazeValue } }
        set { lock.withLock { hazeValue = newValue } }
    }

    private var duelValue: Float = 0
    var duelDistance: Float {
        get { lock.withLock { duelValue } }
        set { lock.withLock { duelValue = newValue } }
    }

    private var tintValue: SIMD3<Float> = [0.60, 0.65, 0.66]
    var tint: SIMD3<Float> {
        get { lock.withLock { tintValue } }
        set { lock.withLock { tintValue = newValue } }
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}
