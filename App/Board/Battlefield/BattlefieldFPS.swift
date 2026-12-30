#if DEBUG
import Foundation
import Observation
import QuartzCore

/// Counts RealityKit scene frames, not a separate display-link timer that could mask render stalls.
@MainActor
@Observable
final class BattlefieldFPS {
    let enabled = ProcessInfo.processInfo.arguments.contains("-showFPS")
    private(set) var label = "— kl/s"
    private var averageStart: CFTimeInterval = 0
    private var sampleStart: CFTimeInterval = 0
    private var averageFrames = 0
    private var sampleFrames = 0

    func frame() {
        guard enabled else { return }
        let now = CACurrentMediaTime()
        if averageStart == 0 {
            averageStart = now
            sampleStart = now
            return
        }
        averageFrames += 1
        sampleFrames += 1
        if now - sampleStart >= 0.5 {
            label = String(format: "%.0f kl/s", Double(sampleFrames) / (now - sampleStart))
            sampleFrames = 0
            sampleStart = now
        }
        if now - averageStart >= 5 {
            print(String(format: "FPS avg=%.1f", Double(averageFrames) / (now - averageStart)))
            averageFrames = 0
            averageStart = now
        }
    }

    func reset() {
        averageStart = 0
        sampleStart = 0
        averageFrames = 0
        sampleFrames = 0
    }
}
#endif
