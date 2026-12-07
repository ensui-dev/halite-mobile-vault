import CoreImage
import CoreImage.CIFilterBuiltins
import HaliteCore
import XCTest
@testable import VaultModel

final class ScanNoticeTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_000)

    /// Frames every 0.25 s from `from` up to and including `to`, as a camera sends them; returns
    /// whether the sentence shows after the last.
    @discardableResult
    func feed(_ n: inout ScanNotice, _ scan: ScanResult, from: TimeInterval, to: TimeInterval) -> Bool {
        var shown = false
        var t = from
        while t <= to + 0.0001 { shown = n.frame(scan, at: t0.addingTimeInterval(t)); t += 0.25 }
        return shown
    }

    func testShowsAfterFiveSecondsOnAQRCodeThatIsntASetupCode() {
        var n = ScanNotice()
        XCTAssertFalse(feed(&n, .notASetupCode, from: 0, to: 4.75))
        XCTAssertTrue(feed(&n, .notASetupCode, from: 5, to: 5))
    }

    func testAShortGapKeepsTheCountALongerOneRestartsIt() {
        var n = ScanNotice()
        feed(&n, .notASetupCode, from: 0, to: 2)
        feed(&n, .nothing, from: 2.25, to: 2.75)
        XCTAssertTrue(feed(&n, .notASetupCode, from: 3, to: 5), "out for under 1 s: the count goes on")

        var m = ScanNotice()
        feed(&m, .notASetupCode, from: 0, to: 2)
        feed(&m, .nothing, from: 2.25, to: 3.5)
        XCTAssertFalse(feed(&m, .notASetupCode, from: 3.75, to: 8.5), "out for over 1 s: the 5 s restart")
        XCTAssertTrue(feed(&m, .notASetupCode, from: 8.75, to: 8.75))
    }

    func testGoesAfterTwoSecondsWithoutOneOrWhenASetupCodeIsFound() {
        var n = ScanNotice()
        XCTAssertTrue(feed(&n, .notASetupCode, from: 0, to: 5))
        XCTAssertTrue(feed(&n, .nothing, from: 5.25, to: 6.75))
        XCTAssertFalse(feed(&n, .nothing, from: 7, to: 7))

        var m = ScanNotice()
        XCTAssertTrue(feed(&m, .notASetupCode, from: 0, to: 5))
        XCTAssertFalse(m.frame(.added(id: 1), at: t0.addingTimeInterval(5.25)))
    }
}

/// The real core reading QR codes drawn here, as the camera's brightness plane.
@MainActor
final class FrameScannerTests: XCTestCase {
    func luma(_ text: String) -> (Data, Int) {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8)
        f.correctionLevel = "M"
        let qr = f.outputImage!.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let side = Int(qr.extent.width) + 64
        var bytes = [UInt8](repeating: 255, count: side * side)
        let ctx = CGContext(data: &bytes, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        let cg = CIContext().createCGImage(qr, from: qr.extent)!
        ctx.draw(cg, in: CGRect(x: 32, y: 32, width: qr.extent.width, height: qr.extent.height))
        return (Data(bytes), side)
    }

    func testASetupCodeIsAddedAndHighlightedOtherQRCodesAreNot() async throws {
        let dir = NSTemporaryDirectory() + "vault-" + UUID().uuidString
        let m = AppModel(store: CoreStore(dir: dir), guard: FakeGuard())
        await m.setup()
        let scanner = try XCTUnwrap(m.frameScanner())

        let blank = Data(repeating: 255, count: 200 * 200)
        XCTAssertEqual(try scanner.scan(luma: blank, width: 200, height: 200, rowStride: 200), .nothing)

        let (site, s1) = luma("https://example.com")
        XCTAssertEqual(try scanner.scan(luma: site, width: s1, height: s1, rowStride: s1), .notASetupCode)

        let (setup, s2) = luma(github)
        guard case .added(let id) = try scanner.scan(luma: setup, width: s2, height: s2, rowStride: s2) else {
            return XCTFail("the setup code is added")
        }
        m.scanned(id)
        XCTAssertEqual(m.accounts.map(\.issuer), ["GitHub"])
        XCTAssertEqual(m.highlighted, [id])

        XCTAssertThrowsError(try scanner.scan(luma: setup, width: s2, height: s2, rowStride: s2)) { e in
            XCTAssertEqual(describe(e), "This account is already in Halite Vault.")
        }
    }
}
