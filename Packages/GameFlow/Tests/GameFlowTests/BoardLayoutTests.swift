import XCTest
import ChessCore
import GameFlow

final class BoardLayoutTests: XCTestCase {
    func testCornersAndRotation() {
        for (side, topLeft, bottomRight) in [(Side.white,"a8","h1"), (.black,"h1","a8")] {
            XCTAssertEqual(BoardLayout.square(column: 0, row: 0, human: side), Square(topLeft))
            XCTAssertEqual(BoardLayout.square(column: 7, row: 7, human: side), Square(bottomRight))
            XCTAssertNil(BoardLayout.square(column: 8, row: 3, human: side))
            var seen = Set<Square>()
            for row in 0..<8 {
                for column in 0..<8 {
                    let square = BoardLayout.square(column: column, row: row, human: side)!
                    XCTAssertEqual(square, BoardLayout.square(column: 7-column, row: 7-row, human: side.opposite))
                    seen.insert(square)
                }
            }
            XCTAssertEqual(seen.count, 64)
        }
    }

    func testCaptureMarkers() {
        let p = Position(fen: "4k3/8/5n2/3pP3/8/8/8/4K3 w - d6 0 2")!
        XCTAssertTrue(BoardLayout.isCapture(from: Square("e5")!, to: Square("d6")!, position: p))
        XCTAssertTrue(BoardLayout.isCapture(from: Square("e5")!, to: Square("f6")!, position: p))
        XCTAssertFalse(BoardLayout.isCapture(from: Square("e5")!, to: Square("e6")!, position: p))
    }
}
