import Foundation

public enum MotionTiming {
    // Measured in the USD skeletons. A king's or bishop's walk contains four full strides.
    public static func walkSpeed(_ asset: String, seconds: Double, travel: Double, distance: Float) -> Float {
        let cycles: Float = asset.contains("king_") || asset.contains("bishop_") ? 4 : 1
        let stride: Float = asset.contains("knight_") ? 1.4 : (asset.contains("soldier_") ? 0.7 : 1)
        return min(3.2, Float(seconds / max(travel, 0.001)) * distance / (cycles * stride))
    }

    // Fraction of each attack at maximum reach. The horse comes down at frame 112 of 90...122.
    public static func impact(_ asset: String) -> Double {
        if asset.hasPrefix("royal_") { return 22.0 / 40.0 }
        if asset.contains("knight_") || asset.hasPrefix("charger_") { return 22.0 / 32.0 }
        if asset.contains("bishop_") { return 0.841 }
        if asset.contains("queen_") { return 0.245 }
        if asset.contains("pavise_") { return 0.547 }
        if asset.hasSuffix("soldier_tk") { return 0.408 }
        if asset.contains("king_") || asset.hasSuffix("soldier_pl") { return 0.373 }
        return 0.55
    }

    // Start closer to contact for the short version, keeping the gesture readable.
    public static func attack(contact: Double, windup: Double) -> (offset: Double, speed: Double) {
        let speed = min(2.5, contact / max(0.001, windup))
        return (max(0, contact - speed * windup), speed)
    }

    public static func lift(_ fraction: Float) -> Float { 2.8 * fraction * (1 - fraction) }
}
