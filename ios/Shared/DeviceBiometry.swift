import LocalAuthentication
import VaultModel

extension Biometry {
    /// This iPhone's, as enrolled now: Face ID or Touch ID only when it can be used.
    static var current: Biometry {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { return .none }
        switch context.biometryType {
        case .faceID: return .faceID
        case .touchID: return .touchID
        default: return .none
        }
    }
}
