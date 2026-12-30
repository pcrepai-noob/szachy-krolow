import Foundation
import GameFlow
import XCTest

final class AboutInfoTests: XCTestCase {
    func testAboutInfoMentionsGPLAndStockfish() throws {
        let catalogURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("../../../../App/Resources/Localizable.xcstrings")
            .standardizedFileURL
        let catalog = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: catalogURL))
                                   as? [String: Any])
        let strings = try XCTUnwrap(catalog["strings"] as? [String: Any])

        func polishText(_ key: String) throws -> String {
            let entry = strings[key] as? [String: Any]
            let localizations = entry?["localizations"] as? [String: Any]
            let polish = localizations?["pl"] as? [String: Any]
            let unit = polish?["stringUnit"] as? [String: Any]
            return try XCTUnwrap(unit?["value"] as? String, "Brak polskiego tekstu dla \(key)")
        }

        XCTAssertTrue(try polishText(AboutInfo.licenseKey).contains("GPLv3"))
        XCTAssertTrue(try polishText(AboutInfo.engineKey).contains("Stockfish 19"))
        XCTAssertTrue(try polishText(AboutInfo.assetsKey).contains("AI"))
        for key in [AboutInfo.titleKey, AboutInfo.sourceKey, AboutInfo.engineWebsiteKey, AboutInfo.closeKey] {
            XCTAssertFalse(try polishText(key).isEmpty)
        }
        XCTAssertEqual(AboutInfo.sourceURL.scheme, "https")
        XCTAssertNotNil(AboutInfo.sourceURL.host)
        XCTAssertEqual(AboutInfo.engineURL.host, "stockfishchess.org")
    }
}
