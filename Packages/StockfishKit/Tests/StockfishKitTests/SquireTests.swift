import ChessCore
import XCTest
@testable import StockfishKit

final class SquireTests: XCTestCase {
    private struct Generator: RandomNumberGenerator {
        var seed: UInt64 = 123
        mutating func next() -> UInt64 {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return seed
        }
    }

    func testRandomLegalMovesBecomeRarerAndStopInVienna() throws {
        let position = try XCTUnwrap(Position(fen: "4k3/8/8/8/8/8/4r3/4K3 w - - 0 1"))
        let legal = position.legalMoves()
        for (index, expected) in [0.35, 0.28, 0.20, 0.14, 0.08, 0].enumerated() {
            let level = EngineLevel.squire(battle: index)
            var generator = Generator()
            var choices = [Move]()
            for _ in 0..<5000 {
                if let move = level.randomMove(in: position, using: &generator) { choices.append(move) }
            }
            XCTAssertTrue(choices.allSatisfy(legal.contains))
            XCTAssertEqual(Double(choices.count) / 5000, expected, accuracy: 0.025)
            if index < 5 {
                XCTAssertGreaterThan(Set(choices).count, 1)
                XCTAssertEqual(level.skill, 0)
                XCTAssertNil(level.elo)
            } else {
                XCTAssertTrue(choices.isEmpty)
                XCTAssertEqual(level.elo, 1320)
                XCTAssertEqual(level.skill, 20)
            }
        }
        XCTAssertEqual(EngineLevel.full.skill, 20)
    }
}
