#if DEBUG
import Foundation
import VaultModel

/// App Store screenshots only (vault.md §12, ios/scripts/app-store-screenshots.sh). When the
/// screenshot UI test sets HALITE_DEMO_VAULT, the app runs on a throwaway vault in a temporary
/// folder, never the real one, seeded with the fictional accounts the test passes, at the
/// test's fixed clock, so every run draws the same codes. Debug builds only: a Release build has
/// none of this.
enum DemoVault {
    private struct Seed: Decodable {
        /// Seconds since 1970: the clock stays there.
        let now: TimeInterval
        let accounts: [Account]

        struct Account: Decodable {
            let link: String
            let issuer: String
            let website: String
        }
    }

    /// The demo model, or nil when the test didn't ask for one.
    @MainActor static func model() -> AppModel? {
        guard let json = ProcessInfo.processInfo.environment["HALITE_DEMO_VAULT"],
              let seed = try? JSONDecoder().decode(Seed.self, from: Data(json.utf8)) else { return nil }
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("demo-vault-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let clock = Date(timeIntervalSince1970: seed.now)
        let model = AppModel(store: CoreStore(dir: dir.path), guard: DemoKeyGuard(), now: { clock })
        Task { @MainActor in
            await model.setup()
            // One main-actor turn, no suspension: Accounts never sees a half-seeded vault, and the
            // first backup is recorded before it could ask for one.
            for account in seed.accounts { _ = model.addLink(Data(account.link.utf8)) }
            for info in model.allAccounts() {
                if let website = seed.accounts.first(where: { $0.issuer == info.issuer })?.website {
                    _ = model.setWebsite(id: info.id, website: website)
                }
            }
            model.backupDone()
            model.highlightShown()
        }
        return model
    }
}

/// A key guard with no hardware and no prompt: the demo vault's key stays in memory. Unlocking
/// again after Lock now is "cancelled", so the Locked screen stays up for its screenshot.
private final class DemoKeyGuard: KeyGuard, @unchecked Sendable {
    private var made = false

    func availability() -> Availability { .ready }
    func keyExists() -> Bool { made }
    func createKey() throws { made = true }
    func deleteKey() { made = false }
    func wrap(_ dataKey: Data) throws -> Data { Data(dataKey.reversed()) }
    func unwrap(_ wrapped: Data, reason: String) throws -> Unwrapped { throw KeyGuardError.cancelled }
}
#endif
