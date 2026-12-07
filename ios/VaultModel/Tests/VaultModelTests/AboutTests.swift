import Foundation
import XCTest
@testable import VaultModel

final class AboutTests: XCTestCase {
    func testTheLines() {
        let a = About(version: "0.2.0", build: "2", core: "0.3.4")
        XCTAssertEqual(a.title, "Halite Vault 0.2.0 (2)")
        XCTAssertEqual(a.core, "Core 0.3.4")
        XCTAssertEqual(a.copyText, "Halite Vault 0.2.0 (2) · Core 0.3.4")
        XCTAssertEqual(About(info: ["CFBundleShortVersionString": "0.2.0", "CFBundleVersion": "2", "HaliteCoreVersion": "0.3.4"]), a)
    }

    /// The repository's VERSION file, which both apps build from: exactly the two keys, an X.Y.Z
    /// version and a positive build number (Android's build checks the same).
    func testTheVersionFileIsWellFormed() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appendingPathComponent("VERSION"), encoding: .utf8)
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        XCTAssertEqual(lines.count, 3, "two lines and a final newline")
        XCTAssertNotNil(lines[0].wholeMatch(of: #/MARKETING_VERSION = (0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)/#), String(lines[0]))
        XCTAssertNotNil(lines[1].wholeMatch(of: #/CURRENT_PROJECT_VERSION = [1-9][0-9]*/#), String(lines[1]))
        XCTAssertEqual(lines[2], "")
        let core = try String(contentsOf: root.appendingPathComponent("ios/CORE_VERSION"), encoding: .utf8)
        XCTAssertNotNil(core.trimmingCharacters(in: .whitespacesAndNewlines).wholeMatch(of: #/[0-9]+\.[0-9]+\.[0-9]+/#))
    }
}
