import ChessCore
import GameFlow
import CoreGraphics
import RealityKit
import simd

/// Maps a screen tap to a board square by casting a ray from the scene camera.
/// Independent of RealityKit's entity hit-testing: each piece is tested against its real
/// visual bounds (so tapping a tall piece's head selects its own square), everything else
/// hits the board plane at y = 0.
enum TapRaycast {
    @MainActor
    static func projection(_ size: CGSize, _ camera: PerspectiveCamera) -> BoardProjection {
        BoardProjection(origin: camera.position(relativeTo: nil), rotation: camera.orientation(relativeTo: nil),
                        width: Float(size.width), height: Float(size.height),
                        horizontalFOV: camera.camera.fieldOfViewInDegrees)
    }

    @MainActor
    static func boardSquare(at point: CGPoint, in size: CGSize, camera: PerspectiveCamera) -> Square? {
        guard size.width > 0, size.height > 0 else { return nil }
        return projection(size, camera).square(onBoard: [Float(point.x), Float(point.y)])
    }

    @MainActor
    static func square(at point: CGPoint, in size: CGSize, camera: PerspectiveCamera,
                       pieces: [Square: BoundingBox]) -> Square? {
        guard size.width > 0, size.height > 0 else { return nil }
        let lens = projection(size, camera)
        let pixel = SIMD2<Float>(Float(point.x), Float(point.y))
        if let ground = lens.plane(pixel), let square = BoardProjection.centralSquare(ground) {
            return square
        }
        return square(origin: camera.position(relativeTo: nil), direction: lens.direction(pixel), pieces: pieces)
    }

    @MainActor
    static func pointOnBoard(at point: CGPoint, in size: CGSize, camera: PerspectiveCamera) -> SIMD3<Float>? {
        guard size.width > 0, size.height > 0 else { return nil }
        return projection(size, camera).plane([Float(point.x), Float(point.y)])
    }

    static func square(origin: SIMD3<Float>, direction: SIMD3<Float>, pieces: [Square: BoundingBox]) -> Square? {
        var best: (t: Float, square: Square)?
        for (square, box) in pieces {
            if let t = boxHit(origin: origin, direction: direction, box: box), t < (best?.t ?? .infinity) {
                best = (t, square)
            }
        }
        if let best { return best.square }
        guard let point = pointOnBoard(origin: origin, direction: direction) else { return nil }
        return SquareMapping.square(at: point)
    }

    private static func pointOnBoard(origin: SIMD3<Float>, direction: SIMD3<Float>) -> SIMD3<Float>? {
        guard direction.y < -1e-5 else { return nil }
        let t = -origin.y / direction.y
        guard t >= 0 else { return nil }
        let point = origin + direction * t
        guard point.x.isFinite, point.z.isFinite else { return nil }
        return [point.x, 0, point.z]
    }

    private static func boxHit(origin: SIMD3<Float>, direction: SIMD3<Float>, box: BoundingBox) -> Float? {
        var near = -Float.infinity, far = Float.infinity
        for axis in 0..<3 {
            if abs(direction[axis]) < 1e-8 {
                if origin[axis] < box.min[axis] || origin[axis] > box.max[axis] { return nil }
                continue
            }
            var t0 = (box.min[axis] - origin[axis]) / direction[axis]
            var t1 = (box.max[axis] - origin[axis]) / direction[axis]
            if t0 > t1 { swap(&t0, &t1) }
            near = max(near, t0); far = min(far, t1)
            if near > far { return nil }
        }
        return far > 0 ? max(near, 0) : nil
    }
}
