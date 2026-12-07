import AuthenticationServices
import VaultModel

/// The system's list of one-time-code identities for AutoFill's suggestions (vault.md §9a).
struct SystemAutoFillIdentities: AutoFillIdentities {
    /// Whether Halite Vault is turned on in Settings › General › AutoFill & Passwords.
    static func enabled() async -> Bool { await ASCredentialIdentityStore.shared.state().isEnabled }

    func replace(with entries: [AutoFillEntry]) async {
        let store = ASCredentialIdentityStore.shared
        guard await store.state().isEnabled else { return }
        let identities: [any ASCredentialIdentity] = entries.map {
            ASOneTimeCodeCredentialIdentity(
                serviceIdentifier: ASCredentialServiceIdentifier(identifier: $0.website, type: .domain),
                label: $0.service,
                recordIdentifier: String($0.id))
        }
        try? await store.replaceCredentialIdentities(identities)
    }

    func removeAll() async {
        try? await ASCredentialIdentityStore.shared.removeAllCredentialIdentities()
    }

    /// The system's own prompt to turn Halite Vault on; true if it was.
    static func requestTurnOn() async -> Bool {
        await ASSettingsHelper.requestToTurnOnCredentialProviderExtension()
    }
}
