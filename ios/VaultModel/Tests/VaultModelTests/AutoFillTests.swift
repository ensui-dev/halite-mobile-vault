import Foundation
import XCTest
@testable import VaultModel

final class AutoFillTests: XCTestCase {
    func testTheHostIsShownAsTheSystemPassedIt() {
        XCTAssertEqual(autoFillHost(identifier: "xn--bcher-kva.example", isURL: false), "xn--bcher-kva.example")
        XCTAssertEqual(autoFillHost(identifier: "https://xn--bcher-kva.example/login?x=1", isURL: true), "xn--bcher-kva.example")
        XCTAssertEqual(autoFillHost(identifier: "https://github-sso.example/", isURL: true), "github-sso.example")
        XCTAssertEqual(autoFillHost(identifier: "https://me@login.example:8443/x", isURL: true), "login.example")
    }

    @MainActor
    func testNoMatchListsEveryAccountServiceNamesInTheDomainFirst() async {
        let dir = NSTemporaryDirectory() + "autofill-" + UUID().uuidString
        let keys = FakeGuard()
        let m = AppModel(store: CoreStore(dir: dir), guard: keys)
        await m.setup()
        m.addLink(Data("otpauth://totp/Bank:me@example.net?secret=JBSWY3DPEHPK3PXP&issuer=Bank".utf8))
        m.addLink(Data("otpauth://totp/GitHub:you@example.net?secret=GEZDGNBVGY3TQOJQ&issuer=GitHub".utf8))
        XCTAssertEqual(autoFillChoices(m.allAccounts(), host: "github-sso.example").map(\.issuer), ["GitHub", "Bank"],
                       "a hint, never a match")
        XCTAssertEqual(m.accounts(forHost: "github-sso.example"), [], "no website: never suggested")

        // [Remember]: the website as the system passed it; the page and its subdomains match now.
        let github = m.allAccounts().first { $0.issuer == "GitHub" }!
        XCTAssertNil(m.setWebsite(id: github.id, website: "github-sso.example"))
        XCTAssertEqual(m.accounts(forHost: "github-sso.example").map(\.issuer), ["GitHub"])
        XCTAssertEqual(m.accounts(forHost: "login.github-sso.example").map(\.issuer), ["GitHub"])
        // As the system may pass it: capitals and a trailing dot match the same (the core lowers and
        // trims the host it matches), while the sheet shows it untouched.
        XCTAssertEqual(m.accounts(forHost: "GitHub-SSO.Example.").map(\.issuer), ["GitHub"])
        XCTAssertEqual(autoFillHost(identifier: "https://GitHub-SSO.Example./login", isURL: true), "GitHub-SSO.Example.")
        let bank = m.allAccounts().first { $0.issuer == "Bank" }!
        XCTAssertNil(m.setWebsite(id: bank.id, website: "Bank.Example."), "Remember with the domain as passed")
        XCTAssertEqual(m.accounts(forHost: "bank.example").map(\.issuer), ["Bank"])
        XCTAssertEqual(m.accounts(forHost: "github-sso.example.evil.example"), [], "a look-alike gets nothing")
        XCTAssertEqual(m.accounts(forHost: "xgithub-sso.example"), [])
    }
}
