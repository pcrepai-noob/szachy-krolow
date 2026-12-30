import ChessCore
import Foundation

enum SquareMapping {
    static func world(_ square: Square) -> SIMD3<Float> {
        [Float(square.file) - 3.5, 0, 3.5 - Float(square.rank)]
    }

    static func square(at point: SIMD3<Float>) -> Square? {
        guard point.x.isFinite, point.z.isFinite,
              point.x >= -4, point.x < 4, point.z > -4, point.z <= 4 else { return nil }
        return Square(file: Int(floor(point.x + 4)), rank: Int(floor(4 - point.z)))
    }
}
