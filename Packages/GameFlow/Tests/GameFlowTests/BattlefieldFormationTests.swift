import ChessCore
import Foundation
import XCTest
@testable import GameFlow

final class BattlefieldFormationTests: XCTestCase {
    func testBothArmiesHaveOneHundredSoldiersForEitherPlayerColor() {
        for human in [Side.white, .black] {
            for side in [Side.white, .black] {
                let positions = BattlefieldFormation.positions(for: side, human: human)
                XCTAssertEqual(positions.count, 100, "human: \(human), army: \(side)")
                XCTAssertEqual(Set(positions).count, 100, "Every soldier needs its own position")
            }
        }
    }

    func testSoldiersStayOutsideDaisAndInFrontOfStartingCamera() {
        let cameraZ: Float = 11 * cos(0.532) - 1.6
        for _ in 0..<20 {
            for human in [Side.white, .black] {
                let playerSign: Float = human == .white ? 1 : -1
                for side in [Side.white, .black] {
                    for position in BattlefieldFormation.positions(for: side, human: human) {
                        XCTAssertGreaterThan(hypot(position.x, position.z), 6)
                        XCTAssertLessThan(position.z * playerSign, cameraZ,
                                          "Soldier at \(position) is behind the player's starting camera")
                    }
                }
            }
        }
    }

    func testThemeGroundHeightIsAppliedToBothArmies() {
        for human in [Side.white, .black] {
            for side in [Side.white, .black] {
                for position in BattlefieldFormation.positions(for: side, human: human, groundY: -0.6) {
                    XCTAssertEqual(position.y, -0.6)
                    XCTAssertGreaterThan(hypot(position.x, position.z), 6)
                }
            }
        }
    }

    func testTwentySoldierSquadsHaveGapsBetweenThem() {
        for human in [Side.white, .black] {
            for side in [Side.white, .black] {
                let positions = BattlefieldFormation.positions(for: side, human: human)
                for start in stride(from: 0, to: positions.count, by: 20) {
                    let squad = positions[start..<(start + 20)]
                    let center = squad.reduce(SIMD3<Float>.zero, +) / 20
                    for position in squad {
                        XCTAssertLessThan(hypot(position.x - center.x, position.z - center.z), 4.8,
                                          "A squad should form a compact group")
                        for other in positions[(start + 20)...] {
                            XCTAssertGreaterThan(hypot(position.x - other.x, position.z - other.z), 1.5,
                                                 "Leave a visible gap between squads")
                        }
                    }
                }
            }
        }
    }

    func testPlayerSoldiersLeaveBoardClearAtStartingAndReverseCamera() {
        // OrbitCamera.initial: pitch 0.532, distance 11, look-ahead 1.6.
        let cameraY: Float = 11 * sin(0.532)
        let cameraZ: Float = 11 * cos(0.532) - 1.6
        for human in [Side.white, .black] {
            for position in BattlefieldFormation.positions(for: human, human: human) {
                for direction: Float in [1, -1] {
                    let camera = SIMD3<Float>(0, cameraY, direction * cameraZ)
                    // Conservative bounds include weapons, cheering and the larger enemy scale.
                    for x: Float in [-0.65, 0.65] {
                        for z: Float in [-0.65, 0.65] {
                            let top = position + SIMD3<Float>(x, 1.5, z)
                            let ground = camera + (top - camera) * (camera.y / (camera.y - top.y))
                            XCTAssertTrue(abs(ground.x) > 4 || abs(ground.z) > 4,
                                          "Soldier at \(position) obscures the board from \(camera)")
                        }
                    }
                }
            }
        }
    }
}
