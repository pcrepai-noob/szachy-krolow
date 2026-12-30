import ChessCore
import Foundation

public enum BattlefieldFormation {
    public static let soldiersPerSide = 100

    public static func positions(for side: Side, human: Side, groundY: Float = -0.03, fixed: Bool = false) -> [SIMD3<Float>] {
        (0..<soldiersPerSide).map { index in
            let sign: Float = side == .white ? 1 : -1
            let squad = index / 20
            let row = index % 20 / 10
            let column = index % 10
            // Five loose, twenty-person detachments. The broad, shallow arc leaves gaps
            // between units and keeps even the player's rear rank before the starting camera.
            let centerX = Float(squad - 2) * 10
            let x = centerX + (Float(column) - 4.5) * 0.85 + (fixed ? 0 : Float.random(in: -0.12...0.12))
            let frontZ = 6.35 - centerX * centerX * 0.007
            let z = frontZ + Float(row) * 0.85 + (fixed ? 0 : Float.random(in: -0.12...0.12))
            return SIMD3<Float>(x, groundY, sign * z)
        }
    }
}
