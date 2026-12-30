import ChessCore
import simd
import XCTest
@testable import GameFlow

final class ArenaViewTests: XCTestCase {
    func testLayerChoicesProtectReadabilityAndReturnToSolidForFightAndPanorama() {
        XCTAssertEqual(ArenaFigures.initial, .paired)
        XCTAssertEqual(ArenaFigures(rawValue: "soft2D"), .paired)
        XCTAssertEqual(ArenaFigures.soft3D.baseOpacity, 1)
        XCTAssertTrue((0.2...0.45).contains(ArenaFigures.soft3D.modelOpacity))
        XCTAssertEqual(ArenaFigures.paired.modelOpacity, 1)
        XCTAssertEqual(ArenaFigures.paired.baseOpacity, 1)
        for option in ArenaFigures.allCases {
            for pitch: Float in [1.03, .pi / 2] {
                XCTAssertEqual(option.visible(pitch: pitch, closeup: false), option)
                XCTAssertEqual(option.visible(pitch: pitch, closeup: true), .models)
            }
            XCTAssertEqual(option.visible(pitch: GrunwaldLook.panoramaPitch, closeup: false), .models)
            if option == .badges || option == .models {
                XCTAssertEqual(option.baseOpacity, 0)
                XCTAssertEqual(option.modelOpacity, 1)
            }
        }
    }

    func testSymbolAndSoldierShareOneTileThroughoutRotation() {
        XCTAssertEqual(ArenaPair(yaw: 0).modelScale, 0.85)
        for degree in 0..<360 {
            let yaw = Float(degree) * .pi / 180
            let pair = ArenaPair(yaw: yaw)
            let turn = simd_quatf(angle: yaw, axis: [0, 1, 0])
            let soldier = turn.inverse.act(pair.modelOffset)
            let sign = turn.inverse.act(pair.symbolOffset)
            XCTAssertGreaterThan(soldier.x - sign.x, 0.28)
            XCTAssertLessThan(soldier.z, sign.z)
            XCTAssertEqual(soldier.y, 0)
            XCTAssertGreaterThanOrEqual(pair.symbolWidth, 0.55)
            if degree % 90 == 0 { XCTAssertEqual(pair.symbolWidth, 0.78, accuracy: 0.001) }
            for x: Float in [-0.46, 0.46] {
                for z: Float in [-0.46, 0.46] {
                    let corner = pair.symbolOffset + turn.act([x, 0, z] * pair.symbolWidth)
                    XCTAssertLessThan(max(abs(corner.x), abs(corner.z)), 0.495)
                }
            }
        }
    }

    func testBothSlidersResizeIndependentlyAndFitTheCorners() {
        for scale in [0.50, 0.58, 0.85, 1.0] {
            for width in [0.50, 0.62, 0.78, 0.90, 1.0] {
                for degree in 0...90 {
                    let yaw = Float(degree) * .pi / 180
                    let pair = ArenaPair(yaw: yaw, modelScale: scale, symbolWidth: width)
                    XCTAssertEqual(pair.modelScale, Float(scale))
                    if degree == 0 { XCTAssertEqual(pair.symbolWidth, Float(width), accuracy: 0.0001) }
                    let unchanged = ArenaPair(yaw: yaw, symbolWidth: width)
                    XCTAssertEqual(pair.symbolOffset, unchanged.symbolOffset)
                    XCTAssertEqual(pair.symbolWidth, unchanged.symbolWidth)
                    XCTAssertEqual(pair.modelOffset, ArenaPair(yaw: yaw).modelOffset)
                    let reach = 0.46 * pair.symbolWidth * (abs(cos(yaw)) + abs(sin(yaw)))
                    XCTAssertLessThan(max(abs(pair.symbolOffset.x), abs(pair.symbolOffset.z)) + reach, 0.495)
                }
            }
        }
    }

    func testTransparencyAffectsOnlyTheActor() {
        let base = ArenaPair(yaw: .pi / 4)
        XCTAssertEqual(base.modelOpacity, 1)
        for value in [0.0, 0.01, 0.35, 0.72, 1.0] {
            let pair = ArenaPair(yaw: .pi / 4, transparency: value)
            XCTAssertEqual(pair.modelOpacity, Float(1 - value), accuracy: 0.0001)
            XCTAssertEqual(pair.symbolOpacity, 1)
            XCTAssertEqual(pair.symbolWidth, base.symbolWidth)
            XCTAssertEqual(pair.symbolOffset, base.symbolOffset)
            XCTAssertEqual(pair.modelOffset, base.modelOffset)
            XCTAssertEqual(pair.modelScale, base.modelScale)
        }
    }

    func testSymbolTransparencyIsIndependentOfModelAndSizes() {
        let base = ArenaPair(yaw: .pi / 4, transparency: 0.35)
        XCTAssertEqual(base.symbolOpacity, 1)
        for value in [0.01, 0.45, 0.99, 1.0] {
            let pair = ArenaPair(yaw: .pi / 4, transparency: 0.35, symbolTransparency: value)
            XCTAssertEqual(pair.symbolOpacity, Float(1 - value), accuracy: 0.0001)
            XCTAssertEqual(pair.modelOpacity, base.modelOpacity)
            XCTAssertEqual(pair.modelScale, base.modelScale)
            XCTAssertEqual(pair.modelOffset, base.modelOffset)
            XCTAssertEqual(pair.symbolWidth, base.symbolWidth)
            XCTAssertEqual(pair.symbolOffset, base.symbolOffset)
        }
    }

    func testBothHalvesSelectTheSamePiece() throws {
        for side in [Side.white, .black] {
            for angled in [false, true] {
                for turn: Float in [0, .pi / 4, .pi / 2] {
                    let camera = view(side, angled: angled, turn: turn)
                    let pair = ArenaPair(yaw: (side == .white ? 0 : .pi) + turn)
                    for square in [Square("a1")!, Square("d8")!, Square("h2")!] {
                        for offset in [pair.modelOffset, pair.symbolOffset] {
                            let point = try XCTUnwrap(camera.project(GrunwaldMotion.world(square) + offset))
                            XCTAssertEqual(camera.arenaSquare(at: point, position: .start, targets: [],
                                                              figures: .paired), square)
                        }
                    }
                }
            }
        }
    }

    func testPairedMovesKeepFeetAndCastlingRookOnTheSamePath() throws {
        let pair = ArenaPair(yaw: .pi)
        var history = MotionHistory()
        for uci in ["e2e4", "g1f3", "e1g1", "a7a8q"] {
            let before = try XCTUnwrap(Position(fen: "4k3/P7/8/8/8/8/4P3/4K1NR w K - 0 1"))
            let castle = try XCTUnwrap(Position(fen: "4k3/8/8/8/8/8/8/4K2R w K - 0 1"))
            let plan = history.plan(try XCTUnwrap(Move(uci: uci)), before: uci == "e1g1" ? castle : before,
                                    ply: 1, pace: .match)
            for step in 0...20 {
                let original = plan.frame(at: plan.unlock * Double(step) / 20)
                let small = pair.moving(original)
                XCTAssertEqual(small.foot, original.foot + pair.modelOffset)
                XCTAssertEqual(small.position, original.position + pair.modelOffset)
                XCTAssertEqual(small.rookPosition, original.rookPosition.map { $0 + pair.modelOffset })
                if let cycle = original.walkCycle {
                    XCTAssertEqual(try XCTUnwrap(small.walkCycle) * pair.modelScale, cycle, accuracy: 0.0001)
                }
                XCTAssertNil(small.camera)
            }
        }
    }

    func testLargeSymbolsUseTheirWholeSquareUnderTallHeads() throws {
        for side in [Side.white, .black] {
            let lens = view(side, angled: true)
            for option in [ArenaFigures.soft3D, .paired] {
                for rank in [0, 1, 6, 7] {
                    for file in 0..<8 {
                        let square = try XCTUnwrap(Square(file: file, rank: rank))
                        for offset: Float in [-0.38, 0, 0.38] {
                            let point = try XCTUnwrap(lens.project(GrunwaldMotion.world(square) + [0, 0, offset]))
                            XCTAssertEqual(lens.arenaSquare(at: point, position: .start, targets: [],
                                                            figures: option), square)
                        }
                    }
                }
            }
        }
    }

    private func view(_ side: Side, angled: Bool = false, width: Float = 430,
                      turn: Float = 0, orbit: Float = 23) -> BoardProjection {
        let look = GrunwaldLook.oversized
        let yaw: Float = (side == .white ? 0 : .pi) + turn
        let start = look.startingView(yaw: yaw, angled: angled)
        let rotation = BoardProjection.rotation(yaw: yaw, pitch: start.pitch)
        let lens = look.lens(orbit: orbit, pitch: start.pitch, yaw: yaw)
        let origin = start.focus + [lens.offsetX, 0, 0] + rotation.act([0, 0, lens.distance])
        return BoardProjection(origin: origin, rotation: rotation, width: width,
                               height: width * 1.33, horizontalFOV: lens.fov)
    }

    func testArenaStartsAtZenithWithTheSameOrientationAs2D() throws {
        for side in [Side.white, .black] {
            let yaw: Float = side == .white ? 0 : .pi
            let look = GrunwaldLook.oversized
            let start = look.startingView(yaw: yaw)
            XCTAssertEqual(start.pitch, .pi / 2)
            XCTAssertEqual(start.focus, .zero)
            let camera = view(side)
            XCTAssertEqual(camera.origin.y, 96, accuracy: 0.001)
            for row in 0..<8 {
                for col in 0..<8 {
                    let square = try XCTUnwrap(BoardLayout.square(column: col, row: row, human: side))
                    let point = try XCTUnwrap(camera.project(GrunwaldMotion.world(square)))
                    XCTAssertEqual(point.x, 215 + (Float(col) - 3.5) * 49.70, accuracy: 0.1)
                    XCTAssertEqual(point.y, 215 * 1.33 + (Float(row) - 3.5) * 49.70, accuracy: 0.1)
                    for x: Float in [-0.48, 0, 0.48] {
                        for z: Float in [-0.48, 0, 0.48] {
                            let tap = try XCTUnwrap(camera.project(GrunwaldMotion.world(square) + [x, 0, z]))
                            XCTAssertEqual(camera.arenaSquare(at: tap, position: .start, targets: []), square)
                        }
                    }
                }
            }
        }
    }

    func testTiltKeepsItsOriginalFocusAndBoardDoesNotShrinkWhenSwitching() {
        let look = GrunwaldLook.oversized
        for yaw: Float in [0, .pi] {
            let angled = look.startingView(yaw: yaw, angled: true)
            XCTAssertEqual(angled.pitch, 1.03)
            XCTAssertEqual(angled.focus, look.initialFocus(yaw: yaw))
            for i in 0...20 {
                let pitch = angled.pitch + (.pi / 2 - angled.pitch) * Float(i) / 20
                let lens = look.lens(orbit: 23, pitch: pitch, yaw: yaw)
                XCTAssertEqual(lens.board, 1, accuracy: 0.001)
                XCTAssertEqual(lens.fov, 5.16, accuracy: 0.001)
                XCTAssertEqual(lens.distance, 96, accuracy: 0.001)
            }
        }
    }

    func testEveryBadgeIsInsideItsOwnTileAndTappableFromEitherSide() throws {
        for side in [Side.white, .black] {
            for angled in [false, true] {
                for width: Float in [320, 375, 430] {
                    let camera = view(side, angled: angled, width: width)
                    let badges = camera.badges(in: .start)
                    XCTAssertEqual(badges.count, 32)
                    for badge in badges {
                        XCTAssertEqual(badge.piece, Position.start[badge.square])
                        XCTAssertGreaterThan(badge.diameter, width * 0.045)
                        XCTAssertEqual(camera.arenaSquare(at: badge.center, position: .start,
                                                          targets: [], badges: badges), badge.square)
                        for j in 0..<16 {
                            let a = Float(j) * .pi / 8
                            let rim = badge.center + SIMD2(cos(a), sin(a)) * (badge.diameter / 2)
                            XCTAssertEqual(camera.square(onBoard: rim), badge.square)
                            let inside = badge.center + (rim - badge.center) * 0.99
                            XCTAssertEqual(camera.arenaSquare(at: inside, position: .start,
                                                              targets: [], badges: badges), badge.square)
                            XCTAssertTrue((0...width).contains(rim.x))
                        }
                    }
                }
            }
        }
    }

    func testRotatingAndPinchingDoNotDetachBadgesFromTiles() {
        for turn: Float in [0.4, 0.78, 1.8, 3.4] {
            let camera = view(.black, turn: turn, orbit: 17)
            let badges = camera.badges(in: .start)
            XCTAssertFalse(badges.isEmpty)
            for badge in badges {
                XCTAssertEqual(camera.square(onBoard: badge.center), badge.square)
            }
        }
    }

    func testBadgesWaitForLandingAndFollowCastlingPromotionAndCaptures() throws {
        let camera = view(.white)
        for (fen, uci, count, kind) in [
            ("4k3/8/8/8/8/8/8/4K2R w K - 0 1", "e1g1", 3, PieceKind.king),
            ("4k3/P7/8/8/8/8/8/4K3 w - - 0 1", "a7a8q", 3, .queen),
            ("4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 1", "e5d6", 3, .pawn),
            ("4k3/8/8/3p4/4P3/8/8/4K3 w - - 0 1", "e4d5", 3, .pawn)
        ] {
            let before = try XCTUnwrap(Position(fen: fen))
            var game = Game(start: before)
            let move = try XCTUnwrap(Move(uci: uci))
            try game.play(move)
            let moving = camera.badges(in: game.position, movingFrom: before)
            XCTAssertEqual(moving.count, uci == "e1g1" ? 1 : 2)
            XCTAssertFalse(moving.contains { $0.square == move.from || $0.square == move.to })
            let landed = camera.badges(in: game.position)
            XCTAssertEqual(landed.count, count)
            XCTAssertEqual(landed.first { $0.square == move.to }?.piece, Piece(kind: kind, side: .white))
        }
    }
}
