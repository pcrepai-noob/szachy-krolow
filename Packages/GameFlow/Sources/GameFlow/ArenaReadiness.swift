/// The board and the figures can finish loading in different GPU frames.
public struct ArenaReadiness: Sendable {
    private var consecutive = 0
    public var ready: Bool { consecutive >= 4 }

    public init() {}

    public mutating func rendered(board: [UInt8], figures: [UInt8]) {
        guard !board.isEmpty, !figures.isEmpty,
              board.filter({ $0 > 48 }).count * 3 >= board.count,
              figures.filter({ $0 > 20 }).count * 5 >= figures.count * 4 else {
            consecutive = 0
            return
        }
        consecutive += 1
    }
}
