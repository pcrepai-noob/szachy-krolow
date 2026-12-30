import ChessCore
import Foundation
import simd

extension GrunwaldMotion {
    public struct Shadow: Sendable {
        public let offset, opacity, diameter, softness: Float
    }

    public struct Frame: Sendable {
        public let finished: Bool
        public var position: SIMD3<Float>
        public var foot: SIMD3<Float>
        public var rookPosition: SIMD3<Float>?
        public var rookCycle: Float?
        public var knightFacing: simd_quatf?
        public var victim: SIMD3<Float>
        public var victimVisible: Bool
        public var facing: Float = 0
        public var victimFacing: Float = 0
        public var compression: Float = 1
        /// Pitch, yaw, roll in radians, applied around the feet.
        public var tilt = SIMD3<Float>.zero
        public var clearance: Float = 0
        public var attackTime: Double?
        public var walkCycle: Float?
        public var jumpFraction: Float?
        public var clipWeight: Float = 1
        public var clipOffset = SIMD3<Float>.zero
        public var deathFraction: Float?
        public var deathWeight: Float = 0
        public var deathOffset = SIMD3<Float>.zero
        public var fallYaw: Float = 0
        public var shadow: Shadow?
        public var camera: Camera?
        public var flash: Float = 0
        public var sparks: Float = 0
        public var heat: Float = 0
        public var fade: Float = 0
        public var takeoffDust: Float?
        public var landingDust: Float?
    }

    public func frame(at time: Double) -> Frame {
        var f = pose(at: time, staged: shot?.start == 0)
        if let shot, time >= shot.start, time < shot.end {
            f.camera = shot.fixed ?? camera(for: f, side: shot.side, time: time)
        }
        return f
    }

    public func landingDust(at time: Double) -> Float? {
        guard let dust, let land = segment(.land) else { return nil }
        let start = strikeHeight > 0 ? unlock : land.start
        let fraction = (time - start) / dust.lifetime
        return (0..<1).contains(fraction) ? Float(fraction) : nil
    }

    public var contactPoint: SIMD3<Float> {
        guard let victimPiece else { return destination }
        if strikeHeight > 0 { return victimOrigin + [0, strikeHeight, 0] }
        if let point = impact?.point {
            let right = SIMD3<Float>(direction.z, 0, -direction.x)
            return victimOrigin + defenderStep - direction * (point.x - point.w) + right * point.y + [0, point.z, 0]
        }
        let size = look.size(of: victimPiece)
        return victimOrigin - direction * size.z / 2 + [0, size.y * 0.53, 0]
    }

    func pose(at time: Double, staged: Bool) -> Frame {
        func t(_ kind: Phase) -> Float { segment(kind)?.progress(time) ?? 0 }
        func smooth(_ p: Float) -> Float { p * p * (3 - 2 * p) }
        let done = time >= unlock
        let arrival = done ? destination : origin
        var f = Frame(finished: done, position: arrival, foot: arrival,
                      victim: victimOrigin, victimVisible: !done && victimPiece != nil && t(.fade) < 1)
        let arena = look == .oversized
        if arena, piece.kind == .knight {
            let from = OversizedPiece.knightRest(at: move.from, side: piece.side)
            let to = OversizedPiece.knightRest(at: move.to, side: piece.side)
            let path = stance - origin
            let takeoff = simd_quatf(angle: atan2(path.x, path.z), axis: [0, 1, 0])
            let attack = simd_quatf(angle: atan2(direction.x, direction.z), axis: [0, 1, 0])
            let airborne = simd_slerp(takeoff, attack, smooth(t(.flight)))
            let heading = simd_slerp(from, airborne, smooth(t(.crouch)))
            let recover = victimPiece == nil ? t(.land) : t(.occupy)
            f.knightFacing = done ? to : reduced ? from : simd_slerp(heading, to, smooth(recover))
        }
        if let rook = castlingRook {
            let start = Self.world(rook.from), end = Self.world(rook.to)
            let p = done ? 1 : reduced ? 0 : t(.approach)
            func location(_ t: Float) -> SIMD3<Float> {
                let x = start + (end - start) * MovePlan.castlingFileProgress(t)
                return x + [0, 0, MovePlan.castlingOffset(rank: rook.from.rank, progress: t)]
            }
            f.rookPosition = location(p)
            if arena, !done, !reduced {
                // Integrate the guard's curved path behind the king.
                var last = start, distance: Float = 0
                for i in 1...20 {
                    let sample = min(p, Float(i) / 20)
                    let here = location(sample)
                    distance += simd_distance(here, last)
                    if sample == p { break }
                    last = here
                }
                f.rookCycle = distance / (2 * Self.stepLength(Piece(kind: .rook, side: piece.side)))
            }
        }
        if done { return f }
        f.fade = t(.fade)
        if reduced { return f }

        let jump = piece.kind == .knight
        let approach = t(.approach), flight = t(.flight), advance = t(.occupy)
        let preparation = t(.prepare)
        let reaction = smooth(t(.reaction))
        // A short acceleration and braking interval keeps the planted portion
        // of a stride close to constant speed.
        func travelFraction(_ p: Float) -> Float {
            let ramp: Float = 0.16
            let t = min(p, 1 - p)
            let x = (t < ramp ? t * t / (2 * ramp) : t - ramp / 2) / (1 - ramp)
            return p > 0.5 ? 1 - x : x
        }
        let progress = arena ? travelFraction(approach) : approach
        let step = progress * Float(steps)
        let strides: Float = piece.kind == .king || piece.kind == .bishop ? 4 : 1
        let stepLength = Self.stepLength(piece)
        let weight = sin(step * .pi)
        let across = strikeHeight > 0 ? min(1, max(0, (flight - 0.35) / 0.45)) : flight
        let travel = jump ? smooth(across) : arena ? progress : approach - 0.045 * sin(step * 2 * .pi) / Float(steps)
        var start = origin
        if !arena, staged, piece.kind == .rook, simd_distance(origin, stance) > Float(steps) {
            start = stance - direction * Float(steps)
        }
        f.position = travel >= 1 ? stance : start + (stance - start) * travel
        let finish = arena ? travelFraction(advance) : smooth(advance)
        f.position += (destination - stance) * finish
        f.victim += defenderStep * smooth(jump ? flight : preparation)
        let turnBack = victimPiece != nil ? advance : jump ? t(.land) : max(0, approach * 4 - 3)
        f.facing = smooth(min(1, (jump ? t(.crouch) : approach) * 3)) * (1 - smooth(turnBack))
        f.victimFacing = smooth(min(1, (jump ? t(.crouch) : approach) * 2))
        let floor = flight > 0.5 ? strikeHeight * (1 - smooth(advance)) : 0
        if jump, let land = segment(.land) {
            let bend = pace.seconds(0.04, 0.12, 0.04), recover = pace.seconds(0.18, 0.18, 0.10)
            let elapsed = max(0, time - land.start)
            let dip = min(elapsed / bend, max(0, 1 - (elapsed - bend) / recover))
            let crouch = sin(.pi * t(.crouch))
            if arena {
                if time < land.end {
                    f.jumpFraction = 0.20 * t(.crouch) + 0.60 * flight + 0.20 * t(.land)
                }
            } else {
                f.compression = 1 - 0.12 * crouch - 0.15 * smooth(Float(dip))
            }
            let arc = 4 * flight * (1 - flight)
            // Cross a packed ring at the top of the jump. Descend onto the
            // defender, then onto the board only once the square is clear.
            f.position.y = floor + (apex - floor) * arc
            let h = f.position.y / apex
            let degree = Float.pi / 180
            if variant == 2 {
                let sign: Float = (destination.x - origin.x) * (destination.z - origin.z) < 0 ? 1 : -1
                f.tilt.z = sign * 12 * degree * sin(.pi * min(1, flight * 0.9 + t(.land) * 0.1))
            }
            if arena {
                let rise = sin(.pi * min(1, flight * 2))
                let noseDown = smooth(min(1, max(0, (flight - 0.5) * 2))) * (1 - smooth(t(.land)))
                f.tilt.x = degree * (-(variant == 3 ? 20 : 14) * rise + (variant == 3 ? 8 : 6) * noseDown)
            } else if variant == 3 {
                let rise = sin(.pi * min(1, flight / 0.62))
                f.tilt.x = degree * (-20 * rise + 8 * smooth(max(0, (flight - 0.62) / 0.38)) * (1 - t(.land)))
            }
            if time >= segment(.flight)!.start {
                f.shadow = Shadow(offset: min(0.36, f.position.y * 0.18), opacity: 0.55 - 0.35 * h,
                                  diameter: 0.70 + 0.25 * h, softness: 0.08 + 0.14 * h)
            }
            if let dust {
                func plume(_ start: Double) -> Float? {
                    let p = (time - start) / dust.lifetime
                    return (0..<1).contains(p) ? Float(p) : nil
                }
                f.takeoffDust = plume(segment(.flight)!.start)
                f.landingDust = landingDust(at: time)
            }
            if !arena, flight > 0 && flight < 1 { f.walkCycle = flight }
        } else if approach < 1, !arena || simd_distance(stance, origin) > 0.10 {
            f.walkCycle = arena ? progress * simd_distance(stance, origin) / (2 * stepLength * strides) : step * 0.5
            if arena {
                let ramp = max(6, Float(segment(.approach)?.duration ?? 0) / 0.10)
                f.clipWeight = smooth(min(1, min(approach, 1 - approach) * ramp))
                f.clipOffset = walkOffset * f.clipWeight
            }
            if piece.kind == .rook, !arena {
                f.compression = 1 - 0.045 * weight * weight
                f.tilt.z = 0.035 * weight
            }
        }
        f.foot = f.position
        guard victimPiece != nil, let response = segment(.reaction) else { return grounded(f) }
        if advance > 0, strikeHeight == 0 {
            f.walkCycle = arena ? finish * simd_distance(destination, stance) / (2 * stepLength * strides) : advance * 0.5
            if arena {
                f.clipWeight = smooth(min(1, min(advance, 1 - advance) * 5))
                f.clipOffset = walkOffset * f.clipWeight
            }
        }
        let contact = segment(.contact) ?? response
        let windup = jump ? segment(.land)! : segment(.prepare)!
        let p = jump ? windup.progress(time) : preparation
        let ready = smooth(min(1, p / 0.70))
        let thrust = smooth(max(0, (p - 0.70) / 0.30))
        let pull = ready - thrust
        let strike = thrust * (1 - reaction)
        // Skeletal time and additive movement are independent. The shield reaches
        // the opponent at the contact boundary even when the attack clip is playing.
        if strikeHeight == 0, attackDuration > 0, time >= windup.start, time < response.end {
            let timing = MotionTiming.attack(contact: clipImpact, windup: windup.duration)
            if time < contact.start {
                f.attackTime = arena && piece.kind == .rook ? Double(p) * clipImpact
                    : timing.offset + (time - windup.start) * timing.speed
            } else {
                // Keep just the follow-through of long multi-strike clips.
                let tail = attackDuration - clipImpact
                f.attackTime = clipImpact + (arena && piece.kind != .rook ? min(tail, 0.48) : tail) * Double(reaction)
            }
            if arena {
                let entry = jump ? smooth(min(1, max(0, (p - 0.22) / 0.50))) : smooth(min(1, p * 4))
                f.clipWeight = entry * (1 - smooth(max(0, (t(.reaction) - 0.62) / 0.38)))
                f.clipOffset = (impact?.offset ?? .zero) * f.clipWeight
            }
        }
        var lunge = reach * strike
        if piece.kind == .rook {
            let degree = Float.pi / 180
            if arena {
                // Step, twist and extension are in the shield skeleton.
                if variant == 2 { f.tilt.x = -3 * degree * pull }
                if variant == 3 { f.tilt.y = -4 * degree * pull }
            } else {
                switch variant {
                case 2:
                    f.tilt.x = degree * (-8 * pull + 12 * strike)
                case 3:
                    f.tilt.y = degree * (-25 * pull + 10 * strike)
                default:
                    f.tilt.x = degree * 5 * pull
                }
                lunge -= 0.11 * pull
            }
        }
        f.position += direction * lunge
        if let fall, time >= contact.start, let fade = segment(.fade) {
            let elapsed = Float(time - contact.start)
            let duration = Float(response.end - contact.start + (segment(.hold) == nil ? fade.duration * 0.40 : 0))
            let progress = min(1, elapsed / duration)
            let weight = smooth(min(1, progress * 5))
            f.deathFraction = fall.start + (fall.end - fall.start) * progress
            f.deathWeight = weight
            f.fallYaw = fall.yaw * smooth(min(1, progress * 2))
            f.deathOffset = fall.offset * weight
            f.deathOffset.y *= smooth(progress)
            f.victim += fall.push * smooth(min(1, elapsed / Float(pace.seconds(0.16, 0.20, 0.10))))
            // No room to lie flat in a packed ring. Fade before crossing a neighbour.
            f.fade = fall.confined ? smooth(min(1, max(0, (progress - 0.15) / 0.30)))
                : smooth(max(0, (t(.fade) - 0.55) / 0.45))
            f.victimVisible = f.fade < 1
        } else if !arena {
            f.victim += recoil * reaction
        }
        if flash, time >= contact.start {
            f.flash = 1 - contact.progress(time)
            f.sparks = Float(min(1, (time - contact.start) / (response.end - contact.start)))
            if !arena { f.heat = reaction }
        }
        return grounded(f, floor: floor)
    }

    private func grounded(_ pose: Frame, floor: Float = 0) -> Frame {
        var f = pose
        let depth: Float = piece.kind == .knight ? 0.62 : 0.53
        let tilt = abs(sin(f.tilt.x)) * depth + abs(sin(f.tilt.z)) * 0.51
        if look == .oversized {
            f.clearance = max(0, tilt - (f.position.y - floor))
            return f
        }
        // The animated mesh can hang below its rest bounds (notably hooves).
        var low: Float = 0
        if f.attackTime != nil {
            switch piece.kind {
            case .king: low = 0.168
            case .queen: low = 0.096
            case .pawn: low = piece.side == .black ? 0.077 : 0
            case .knight: low = 0.050
            case .bishop: low = 0.034
            case .rook: low = 0.001
            }
        } else if f.walkCycle != nil, piece.kind == .knight { low = 0.049 }
        f.clearance = max(0, tilt + low - OversizedPiece.baseHeight - (f.position.y - floor))
        return f
    }
}
