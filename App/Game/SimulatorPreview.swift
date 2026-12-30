#if DEBUG
import Foundation

/// Only active for local Debug previews. The Mac waits for the menu or the
/// completed board and gives the simulator another two seconds to draw it.
enum SimulatorPreview {
    static func ready() {
        #if targetEnvironment(simulator)
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-previewReady"), i + 1 < args.count else { return }
        let name = args[i + 1]
        guard name.hasPrefix("preview-"), name.count < 90,
              name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }) else { return }
        let target = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try? Data("ready".utf8).write(to: target, options: .atomic)
        #endif
    }
}
#endif
