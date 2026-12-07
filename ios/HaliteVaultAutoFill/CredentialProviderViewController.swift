import AuthenticationServices
import HaliteUI
import SwiftUI
import VaultModel

/// AutoFill for codes (vault.md §9a): the system's sheet over another app. Every fill asks for
/// Face ID, Touch ID or the passcode first, with no reuse of the app's 1-minute window, and no
/// code is filled or shown before that.
final class CredentialProviderViewController: ASCredentialProviderViewController {
    private lazy var model = AppModel(
        store: CoreStore(dir: VaultFolder.location().path),
        guard: SecureEnclaveKeyGuard(.autoFill),
        autoFill: SystemAutoFillIdentities(),
        flags: GroupFlags())

    /// A page or app asked for a code: the sheet, matched to its domain.
    override func prepareOneTimeCodeCredentialList(for serviceIdentifiers: [ASCredentialServiceIdentifier]) {
        let host = serviceIdentifiers.first.map { autoFillHost(identifier: $0.identifier, isURL: $0.type == .URL) }
        show(.page(host: host))
    }

    /// A QuickType suggestion was chosen (one of the system's list, for an account with a Website).
    override func prepareInterfaceToProvideCredential(for credentialRequest: any ASCredentialRequest) {
        guard let identity = credentialRequest.credentialIdentity as? ASOneTimeCodeCredentialIdentity,
              let id = identity.recordIdentifier.flatMap(UInt64.init) else { return cancel() }
        show(.account(id: id, host: identity.serviceIdentifier.identifier))
    }

    /// Never without the sheet: every fill needs the device's own unlock.
    override func provideCredentialWithoutUserInteraction(for credentialRequest: any ASCredentialRequest) {
        extensionContext.cancelRequest(withError: NSError(domain: ASExtensionErrorDomain, code: ASExtensionError.userInteractionRequired.rawValue))
    }

    private func show(_ request: AutoFillRequest) {
        let sheet = AutoFillSheet(model: model, request: request, fill: { [weak self] code in self?.fill(code) }, cancel: { [weak self] in self?.cancel() })
            .haliteTheme(.vault, dark: nil)
        let host = UIHostingController(rootView: sheet)
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }

    /// Fills and closes. A website just remembered reaches the system's list first: the
    /// extension ends with the request.
    private func fill(_ code: String) {
        Task { @MainActor in
            await model.autoFillSynced()
            model.lock()
            _ = await extensionContext.completeOneTimeCodeRequest(using: ASOneTimeCodeCredential(code: code))
        }
    }

    private func cancel() {
        model.lock()
        extensionContext.cancelRequest(withError: NSError(domain: ASExtensionErrorDomain, code: ASExtensionError.userCanceled.rawValue))
    }
}
