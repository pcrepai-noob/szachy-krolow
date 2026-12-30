import Foundation
import XCTest
@testable import GameFlow

final class BattlefieldThemeTests: XCTestCase {
    func testMissingOrEmptyDirectoryRetainsLegacyEnvironment() throws {
        XCTAssertTrue(BattlefieldTheme.load(from: nil).isEmpty)
        try withThemes { directory in
            XCTAssertTrue(BattlefieldTheme.load(from: directory).isEmpty)
            XCTAssertTrue(BattlefieldTheme.load(from: directory.appendingPathComponent("missing")).isEmpty)
            XCTAssertNil(BattlefieldTheme.selected(id: "old-choice", in: []))
        }
    }

    func testLoadsContractSortsByOrderAndResolvesFilesWithinEachTheme() throws {
        try withThemes { directory in
            try writeTheme("grunwald-burza", order: 10, in: directory)
            try writeTheme("grunwald-swit", order: 0, in: directory)
            let themes = BattlefieldTheme.load(from: directory)
            XCTAssertEqual(themes.map(\.id), ["grunwald-swit", "grunwald-burza"])
            let theme = try XCTUnwrap(themes.first)
            XCTAssertEqual(theme.name, "Grunwald — świt")
            XCTAssertEqual(theme.sun.color, [1, 0.82, 0.6])
            XCTAssertEqual(theme.sun.from, [-14, 7, -28])
            XCTAssertEqual(theme.sun.intensity, 7000)
            XCTAssertEqual(theme.ibl, 1.3)
            XCTAssertEqual(theme.fog.color, [0.62, 0.6, 0.55])
            XCTAssertEqual(theme.fog.strength, 1)
            XCTAssertEqual(theme.groundY, -0.6)
            XCTAssertEqual(theme.fires, [[-5, 1, -5], [5, 1, 5]])
            XCTAssertEqual(theme.resourceURL(theme.sky)?.resolvingSymlinksInPath().path,
                           directory.appendingPathComponent("grunwald-swit/sky.jpg").resolvingSymlinksInPath().path)
            XCTAssertEqual(BattlefieldTheme.selected(id: "grunwald-burza", in: themes)?.id, "grunwald-burza")
            XCTAssertEqual(BattlefieldTheme.selected(id: "removed-theme", in: themes)?.id, "grunwald-swit")
            let decoded = try JSONDecoder().decode(BattlefieldTheme.self, from: JSONEncoder().encode(theme))
            XCTAssertEqual(decoded.id, theme.id)
            XCTAssertEqual(decoded.fires, theme.fires)
        }
    }

    func testChapterMeasurementsAlignTheFeetAndPreserveArenaHeight() throws {
        try withThemes { directory in
            let key = #""fires":"#
            let bounds = #""pieceMeasurements":{"king_pl":{"span":[0.42,0.84,0.48],"soles":[0.006,0.46,-0.025]}},"#
            try writeTheme("niemcza-1017", order: 0, in: directory, replacing: (key, bounds + key))
            let invalid = bounds.replacingOccurrences(of: "0.84", with: "0")
            try writeTheme("flattened", order: 1, in: directory, replacing: (key, invalid + key))
            let themes = BattlefieldTheme.load(from: directory)
            XCTAssertEqual(themes.map(\.id), ["niemcza-1017"])
            let measured = try XCTUnwrap(themes.first?.pieceMeasurements?["king_pl"])
            let king = OversizedPiece(.king, side: .white, measured: measured)
            XCTAssertEqual(king.translation + measured.soles * king.scale, .zero)
            XCTAssertEqual(king.size.y, OversizedPiece.size(.king).y, accuracy: 0.00001)
            XCTAssertEqual(king.size.x, king.size.y / 2, accuracy: 0.00001)
        }
    }

    func testIncompleteAndMalformedThemesAreSkippedWithoutHidingValidOnes() throws {
        try withThemes { directory in
            try writeTheme("valid", order: 0, in: directory)
            try writeTheme("no-sky", order: 1, in: directory)
            try FileManager.default.removeItem(at: directory.appendingPathComponent("no-sky/sky.jpg"))
            try writeTheme("no-scenery", order: 2, in: directory)
            try FileManager.default.removeItem(at: directory.appendingPathComponent("no-scenery/scenery.usdz"))
            try writeTheme("broken-json", order: 3, in: directory)
            try Data("{broken".utf8).write(to: directory.appendingPathComponent("broken-json/theme.json"))
            try writeTheme("bad-vector", order: 4, in: directory, replacing: ("[1,0.82,0.6]", "[1,0.82]"))
            try writeTheme("negative-fog", order: 5, in: directory, replacing: ("\"strength\":1.0", "\"strength\":-1.0"))
            XCTAssertEqual(BattlefieldTheme.load(from: directory).map(\.id), ["valid"])
        }
    }

    private func withThemes(_ body: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(directory)
    }

    private func writeTheme(_ id: String, order: Int, in directory: URL,
                            replacing replacement: (String, String)? = nil) throws {
        let folder = directory.appendingPathComponent(id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var json = """
        {"id":"\(id)","name":"Grunwald — świt","order":\(order),"sky":"sky.jpg",
         "sun":{"color":[1,0.82,0.6],"intensity":7000,"from":[-14,7,-28]},"ibl":1.3,
         "fog":{"color":[0.62,0.6,0.55],"strength":1.0},"groundY":-0.6,
         "fires":[[-5,1,-5],[5,1,5]],"scenery":"scenery.usdz"}
        """
        if let replacement { json = json.replacingOccurrences(of: replacement.0, with: replacement.1) }
        try Data(json.utf8).write(to: folder.appendingPathComponent("theme.json"))
        for file in ["sky.jpg", "scenery.usdz"] { try Data([0]).write(to: folder.appendingPathComponent(file)) }
    }
}
