import CryptoKit
import Foundation
import LocalAuthentication
import Security
import VaultModel

/// The vault key on iPhone: a P-256 key made inside the Secure Enclave, which never leaves it.
/// The data key is ECIES-encrypted to its public key (no prompt needed); decrypting needs the
/// private key, which the Enclave uses only after Face ID, Touch ID or the passcode, every time.
///
/// DM29: the key survives changes to the enrolled faces or fingers (.biometryAny); only removing
/// the passcode deletes it, which iOS does by itself (kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly).
/// The biometry state is recorded (in the keychain, this device only, like the key) only to notice
/// a change: then that unlock asks for the passcode rather than a face or finger, and Accounts
/// warns once.
///
/// iOS hashes the enrolled faces differently for the app and for its AutoFill extension, so each
/// keeps its own record (`Process`): compared with the other's, every unlock would look like a
/// change.
///
/// The simulator has no Secure Enclave, so there the key is a software key in the keychain;
/// only for development.
final class SecureEnclaveKeyGuard: KeyGuard, @unchecked Sendable {
    enum Process {
        /// Records the state when the key is made: no record later means Face ID or Touch ID was
        /// set up since, a change (DM29).
        case app
        /// Has no record until its first unlock, which asks for the passcode (it can't tell a
        /// change from a first use) and records the state, without a warning.
        case autoFill

        var biometryStateAccount: String {
            switch self {
            case .app: "sh.halite.vault.key.biometry-state"
            case .autoFill: "sh.halite.vault.key.biometry-state.autofill"
            }
        }
    }

    private let tag = Data("sh.halite.vault.key".utf8)
    private let process: Process
    /// The keychain item holding the biometry state this process last unlocked under: this device
    /// only, like the key, so no device backup or restore carries it.
    private var biometryStateAccount: String { process.biometryStateAccount }

    init(_ process: Process = .app) { self.process = process }
    private let algorithm = SecKeyAlgorithm.eciesEncryptionCofactorX963SHA256AESGCM

    func availability() -> Availability {
        var error: NSError?
        if LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) {
            #if targetEnvironment(simulator)
            return .ready
            #else
            return SecureEnclave.isAvailable ? .ready : .unavailable
            #endif
        }
        return error?.code == LAError.passcodeNotSet.rawValue ? .noPasscode : .unavailable
    }

    func keyExists() -> Bool { (try? privateKey(context: nil)) != nil }

    func createKey() throws {
        deleteKey()
        var cfError: Unmanaged<CFError>?
        #if targetEnvironment(simulator)
        let flags: SecAccessControlCreateFlags = [.biometryAny, .or, .devicePasscode]
        #else
        let flags: SecAccessControlCreateFlags = [.privateKeyUsage, .biometryAny, .or, .devicePasscode]
        #endif
        guard let access = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, flags, &cfError) else {
            throw cfError!.takeRetainedValue() as Error
        }
        var attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeySizeInBits as String: 256,
            kSecPrivateKeyAttrs as String: [
                kSecAttrIsPermanent as String: true,
                kSecAttrApplicationTag as String: tag,
                kSecAttrAccessControl as String: access,
            ] as [String: Any],
        ]
        #if !targetEnvironment(simulator)
        attributes[kSecAttrTokenID as String] = kSecAttrTokenIDSecureEnclave
        #endif
        guard SecKeyCreateRandomKey(attributes as CFDictionary, &cfError) != nil else {
            throw cfError!.takeRetainedValue() as Error
        }
        try saveBiometryState(Self.biometryState())
    }

    func deleteKey() {
        SecItemDelete([
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: tag,
        ] as CFDictionary)
        // Both processes' records go with the key: a new key starts from fresh ones.
        for p in [Process.app, .autoFill] {
            SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: p.biometryStateAccount] as CFDictionary)
        }
    }

    func wrap(_ dataKey: Data) throws -> Data {
        guard let key = try privateKey(context: nil), let pub = SecKeyCopyPublicKey(key) else { throw KeyGuardError.noKey }
        var cfError: Unmanaged<CFError>?
        guard let wrapped = SecKeyCreateEncryptedData(pub, algorithm, dataKey as CFData, &cfError) else {
            throw cfError!.takeRetainedValue() as Error
        }
        return wrapped as Data
    }

    func unwrap(_ wrapped: Data, reason: String) throws -> Unwrapped {
        guard keyExists() else { throw KeyGuardError.noKey }
        let current = Self.biometryState()
        let recorded = loadBiometryState()
        let firstUse = process == .autoFill && recorded == nil && current != nil
        let changed = !firstUse && biometryChanged(recorded: recorded, current: current)
        // Ask first, with the system prompt, then hand the authenticated context to the key: the
        // Enclave accepts it without asking again. Asking explicitly also makes the simulator's
        // software key prompt. After a change (or the extension's first use), the passcode only.
        let context = LAContext()
        if changed || firstUse {
            try Self.authenticateWithPasscode(context, reason: reason)
        } else {
            try Self.authenticate(context, reason: reason)
        }
        guard let key = try privateKey(context: context) else { throw KeyGuardError.noKey }
        var cfError: Unmanaged<CFError>?
        guard let data = SecKeyCreateDecryptedData(key, algorithm, wrapped as CFData, &cfError) else {
            throw Self.map(cfError!.takeRetainedValue() as Error)
        }
        // The new faces or fingers are the reference from now on, so the warning shows once.
        if changed || firstUse { try? saveBiometryState(current) }
        return Unwrapped(dataKey: data as Data, biometryChanged: changed)
    }

    private func privateKey(context: LAContext?) throws -> SecKey? {
        var query: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: tag,
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecReturnRef as String: true,
        ]
        if let context { query[kSecUseAuthenticationContext as String] = context }
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let item else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        return (item as! SecKey)
    }

    private func biometryStateQuery() -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: biometryStateAccount]
    }

    /// Saved with the key and after a change; none when no Face ID or Touch ID is enrolled.
    private func saveBiometryState(_ state: Data?) throws {
        SecItemDelete(biometryStateQuery() as CFDictionary)
        guard let state else { return }
        var item = biometryStateQuery()
        item[kSecValueData as String] = state
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }

    private func loadBiometryState() -> Data? {
        var query = biometryStateQuery()
        query[kSecReturnData as String] = true
        var item: CFTypeRef?
        return SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess ? item as? Data : nil
    }

    /// The enrolled faces or fingers as a hash (nil without biometrics); changes when they change.
    private static func biometryState() -> Data? {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        return context.domainState.biometry.stateHash
    }

    /// Face ID, Touch ID or the passcode, through the system prompt; blocks until it's answered.
    private static func authenticate(_ context: LAContext, reason: String) throws {
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var failure: Error?
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { ok, error in
            if !ok { failure = error ?? KeyGuardError.cancelled }
            done.signal()
        }
        done.wait()
        if let failure { throw map(failure) }
    }

    /// The passcode, not a face or finger: the system's passcode prompt for an access rule that
    /// allows only the passcode. The simulator can't evaluate access rules (LAError -1020, "not
    /// supported on iOS Simulator"), so there it's the usual prompt.
    private static func authenticateWithPasscode(_ context: LAContext, reason: String) throws {
        #if targetEnvironment(simulator)
        try authenticate(context, reason: reason)
        #else
        var cfError: Unmanaged<CFError>?
        guard let passcodeOnly = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, [.devicePasscode], &cfError) else {
            throw cfError!.takeRetainedValue() as Error
        }
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var failure: Error?
        context.evaluateAccessControl(passcodeOnly, operation: .useItem, localizedReason: reason) { ok, error in
            if !ok { failure = error ?? KeyGuardError.cancelled }
            done.signal()
        }
        done.wait()
        if let failure { throw map(failure) }
        #endif
    }

    /// The person dismissing the prompt is not an error to show.
    private static func map(_ error: Error) -> Error {
        let e = error as NSError
        let cancels: Set<Int> = [LAError.userCancel.rawValue, LAError.systemCancel.rawValue, LAError.appCancel.rawValue]
        if (e.domain == LAErrorDomain && cancels.contains(e.code)) || (e.domain == NSOSStatusErrorDomain && e.code == Int(errSecUserCanceled)) {
            return KeyGuardError.cancelled
        }
        if e.domain == NSOSStatusErrorDomain && e.code == Int(errSecItemNotFound) { return KeyGuardError.noKey }
        return error
    }
}
