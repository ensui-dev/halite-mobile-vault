import CryptoKit
import Foundation
import LocalAuthentication
import Security
import VaultModel

/// The vault key on iPhone: a P-256 key made inside the Secure Enclave, which never leaves it.
/// The data key is ECIES-encrypted to its public key (no prompt needed); decrypting needs the
/// private key, which the Enclave uses only after Face ID, Touch ID or the passcode, every time.
///
/// D30 (new biometrics invalidate the key, as on Android): with the passcode allowed as an
/// alternative, iOS would keep the key usable through the passcode after Face ID changes. So the
/// biometry state is recorded when the key is made, and any change deletes the key: the person
/// restores from the backup. Removing the passcode deletes the key by itself
/// (kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly).
///
/// The simulator has no Secure Enclave, so there the key is a software key in the keychain;
/// only for development.
final class SecureEnclaveKeyGuard: KeyGuard, @unchecked Sendable {
    private let tag = Data("sh.halite.vault.key".utf8)
    private let biometryStateKey = "vault-key-biometry-state"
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
        let flags: SecAccessControlCreateFlags = [.biometryCurrentSet, .or, .devicePasscode]
        #else
        let flags: SecAccessControlCreateFlags = [.privateKeyUsage, .biometryCurrentSet, .or, .devicePasscode]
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
        UserDefaults.standard.set(Self.biometryState(), forKey: biometryStateKey)
    }

    func deleteKey() {
        SecItemDelete([
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: tag,
        ] as CFDictionary)
        UserDefaults.standard.removeObject(forKey: biometryStateKey)
    }

    func wrap(_ dataKey: Data) throws -> Data {
        guard let key = try privateKey(context: nil), let pub = SecKeyCopyPublicKey(key) else { throw KeyGuardError.noKey }
        var cfError: Unmanaged<CFError>?
        guard let wrapped = SecKeyCreateEncryptedData(pub, algorithm, dataKey as CFData, &cfError) else {
            throw cfError!.takeRetainedValue() as Error
        }
        return wrapped as Data
    }

    func unwrap(_ wrapped: Data, reason: String) throws -> Data {
        // D30: Face ID or Touch ID changed since the key was made → the key is gone.
        if UserDefaults.standard.data(forKey: biometryStateKey) != Self.biometryState() {
            deleteKey()
            throw KeyGuardError.invalidated
        }
        // Ask first, with the system prompt, then hand the authenticated context to the key: the
        // Enclave accepts it (deviceOwnerAuthentication satisfies biometry-or-passcode) without
        // asking again. Asking explicitly also makes the simulator's software key prompt.
        let context = LAContext()
        try Self.authenticate(context, reason: reason)
        guard let key = try privateKey(context: context) else { throw KeyGuardError.noKey }
        var cfError: Unmanaged<CFError>?
        guard let data = SecKeyCreateDecryptedData(key, algorithm, wrapped as CFData, &cfError) else {
            throw Self.map(cfError!.takeRetainedValue() as Error)
        }
        return data as Data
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
