import ChessCore
import simd

extension GrunwaldMotion {
    public struct Shot: Sendable {
        public let start, end: Double
        let side: SIMD3<Float>
        var angle: Float = 0
        var slope: Float = 0
        var distance: Float = 0
        var fixed: Camera?
        public internal(set) var dimmed: Set<Square> = []
    }

    public struct Camera: Sendable {
        public let eye, target, side: SIMD3<Float>
        public let fov: Float
    }

    // A cut borrows only part of the movement. Legacy looks require a clear shoulder.
    func chooseShot() -> Shot? {
        let longMarch = piece.kind == .rook && simd_distance(origin, stance) > Float(steps)
        let start = pace == .cinematic || piece.kind == .knight || longMarch ? 0
            : (segment(.prepare)?.start ?? 0)
        let end = pace == .match ? segment(.occupy)?.start ?? unlock : unlock
        let side = SIMD3<Float>(-direction.z, 0, direction.x)
        if look == .oversized {
            // Match cuts in at the wind-up. Keep the whole jump in one shot.
            let shortCut = pace == .match || simd_distance(origin, stance) > 1.4
            let enter = shortCut ? segment(.prepare)?.start ?? 0 : 0
            return arenaShot(start: enter, end: end, side: side)
        }
        for axis in [side, -side] {
            var clear = true
            for i in 0...24 {
                let t = start + (end - start) * Double(i) / 24
                let frame = pose(at: t, staged: start == 0)
                let eye = camera(for: frame, side: axis, time: t).eye
                if abs(eye.z) > 5.1 || abs(eye.x) > 8 || obstructed(eye, frame.position)
                    || (frame.victimVisible && obstructed(eye, frame.victim)) {
                    clear = false
                    break
                }
            }
            if clear { return Shot(start: start, end: end, side: axis) }
        }
        return nil
    }

    private func arenaShot(start: Double, end: Double, side: SIMD3<Float>) -> Shot {
        var samples = (0...24).map { start + (end - start) * Double($0) / 24 }
        if let flight = segment(.flight) {
            samples += (0...12).map { flight.start + flight.duration * Double($0) / 12 }
        }
        samples += phases.map(\.start).filter { $0 >= start }
        let poses = samples.map { pose(at: $0, staged: start == 0) }
        var best = Shot(start: start, end: end, side: side)
        var lowestCost = Float.infinity
        for axis in [side, -side] {
            for angle: Float in [0.20, -0.21, 0.42, -0.45, 0] {
                for slope: Float in [0.12, 0.34, 0.56] {
                    var cut = Shot(start: start, end: end, side: axis, angle: angle, slope: slope)
                    // Fit one lens to the entire action, then test occlusion
                    // with that exact lens, including takeoff and landing.
                    for (pose, time) in zip(poses, samples) {
                        let view = camera(for: pose, side: axis, time: time, cut: cut)
                        cut.distance = max(cut.distance, simd_distance(view.eye, view.target))
                    }
                    // Allow for extrema between samples. Store exactly the
                    // same frame used to test visibility for playback.
                    cut.distance *= 1.01
                    var background = Set<Square>()
                    let view = camera(for: poses[0], side: axis, time: start, cut: cut)
                    cut.fixed = view
                    for frame in poses {
                        let back = simd_normalize(view.eye - view.target)
                        let right = simd_normalize(simd_cross([0, 1, 0], back))
                        let up = simd_cross(back, right)
                        func check(_ center: SIMD3<Float>, _ piece: Piece) {
                            let size = look.size(of: piece)
                            let middle = center + [0, size.y / 2, 0]
                            let ray = middle - view.eye
                            for other in crowd where !cut.dimmed.contains(other.square) {
                                let delta = other.center + [0, other.height / 2, 0] - view.eye
                                let ratio = simd_dot(delta, back) / simd_dot(ray, back)
                                if ratio <= 0 { continue }
                                let difference = delta - ray * ratio
                                let width = other.radius + min(0.65, size.z / 2) * ratio
                                guard abs(simd_dot(difference, right)) < width,
                                      abs(simd_dot(difference, up)) < (other.height + size.y * ratio) / 2 else { continue }
                                if ratio < 1 { cut.dimmed.insert(other.square) }
                                else { background.insert(other.square) }
                            }
                        }
                        check(frame.position, piece)
                        if let victimPiece, frame.victimVisible { check(frame.victim, victimPiece) }
                    }
                    let cost = Float(cut.dimmed.count) * 4 + Float(background.count) * 0.5
                        + slope * 2 + abs(angle - 0.20) + cut.distance * 0.22
                    if cost < lowestCost { best = cut; lowestCost = cost }
                }
            }
        }
        return best
    }

    private func obstructed(_ eye: SIMD3<Float>, _ subject: SIMD3<Float>) -> Bool {
        let a = SIMD2(eye.x, eye.z)
        let path = SIMD2(subject.x, subject.z) - a
        for other in crowd {
            let point = SIMD2(other.center.x, other.center.z)
            let t = simd_clamp(simd_dot(point - a, path) / simd_length_squared(path), 0, 1)
            if simd_distance(point, a + path * t) < other.radius + 0.21 * t,
               eye.y + (subject.y - eye.y) * t < other.height { return true }
        }
        return false
    }

    func camera(for frame: Frame, side: SIMD3<Float>, time: Double, cut: Shot? = nil) -> Camera {
        let arena = look == .oversized
        let shot = cut ?? self.shot
        let jump = piece.kind == .knight
        let height = frame.position.y
        let midpoint = (frame.foot + victimOrigin) * 0.5
        var target = victimPiece == nil ? frame.foot : midpoint + direction * 0.075
        target.y = 0.72 + (victimPiece == nil ? height : height * 0.5)
        let approach = segment(.approach)?.progress(time) ?? 1
        let angle: Float
        var fallenHead: SIMD3<Float>?
        if arena, let shot {
            angle = shot.angle
            let entry = shot.start > 0 ? stance : origin
            target = (entry + victimOrigin) * 0.5
            if let fall, let victimPiece, !fall.confined, simd_length_squared(fall.push) > 0 {
                // In the death pose the head is well outside the upright
                // silhouette. Include the end of the fall before cutting.
                let length = max(1.80, look.size(of: victimPiece).y)
                let end = defenderStep + fall.push + simd_normalize(fall.push) * length
                target += end * 0.36
                fallenHead = victimOrigin + end + [0, 0.25, 0]
            }
            target.y = jump ? (look.size(of: piece).y + apex) * 0.5 : 0.90
        } else {
            angle = piece.kind == .rook ? 0.32 * (1 - approach) : 0
        }
        let axis = side * cos(angle) + direction * sin(angle)
        var eye = target + axis * 3.60
        eye.y = 1.25 + (jump ? target.y - 0.72 : 0)
        if arena, let shot { eye.y = target.y + shot.slope * 3.60 }
        if shake { eye.y += 0.018 * sin(frame.flash * 2 * .pi) }
        let back = simd_normalize(eye - target)
        let right = simd_normalize(simd_cross(SIMD3<Float>(0, 1, 0), back))
        let up = simd_cross(back, right)
        let fov: Float = 42
        let bound = tan(fov * .pi / 360) * 0.94

        // Solve for the minimum distance along the optical axis. Keep the
        // horizontal lens and the model scale fixed, including in the shorter lab.
        func fit(_ center: SIMD3<Float>, _ piece: Piece, moving: Bool) -> Float {
            let size = look.size(of: piece)
            var halfDepth = size.z / 2
            var halfWidth = size.x / 2
            var height = size.y + (arena ? 0 : OversizedPiece.baseHeight)
            if moving {
                switch piece.kind {
                case .knight: halfDepth = 0.64; height = 1.83
                case .rook: halfDepth = 0.54 + 0.24 * (1 - approach)
                case .bishop, .king: halfDepth = 1.27; halfWidth = 1.10; height = 2.0
                case .queen: halfDepth = 0.81; halfWidth = 1.34; height = 2.0
                case .pawn: halfDepth = 0.67; halfWidth = 0.86; height = 1.35
                }
                if arena {
                    halfDepth = max(size.z / 2, piece.kind == .rook ? 0.54 : 0.60)
                    halfWidth = max(size.x / 2, 0.52)
                    height = size.y
                }
                halfDepth += height * abs(sin(frame.tilt.x)) + halfWidth * abs(sin(frame.tilt.y))
                halfWidth += height * abs(sin(frame.tilt.z))
                height += frame.clearance
            }
            let relative = center - target + SIMD3<Float>(0, height / 2, 0)
            func extent(_ plane: SIMD3<Float>) -> Float {
                simd_dot(relative, plane) + halfDepth * abs(simd_dot(direction, plane))
                    + halfWidth * abs(simd_dot(side, plane)) + height / 2 * abs(plane.y)
            }
            return max(extent(back + right / bound), extent(back - right / bound),
                       extent(back + up / (bound * aspect)), extent(back - up / (bound * aspect)))
        }
        var distance = max(arena ? 2.8 : simd_distance(eye, target), fit(frame.position, piece, moving: true))
        if let victimPiece, frame.victimVisible {
            distance = max(distance, fit(frame.victim, victimPiece, moving: false))
        }
        if arena, let shot {
            if let fallenHead {
                let v = fallenHead - target
                let horizontal = abs(simd_dot(v, right)) / bound
                let vertical = abs(simd_dot(v, up)) / (bound * aspect)
                distance = max(distance, simd_dot(v, back) + max(horizontal, vertical) + 0.25)
            }
            distance = max(distance, shot.distance)
            if !jump {
                target.y += max(0, distance * aspect * tan(fov * .pi / 360) * 0.47 - 0.90)
            }
        }
        return Camera(eye: target + back * distance, target: target, side: side, fov: fov)
    }
}
