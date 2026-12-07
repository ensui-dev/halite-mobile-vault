/// What the phone unlocks Halite Vault with, for pattern 17's sentence (D11, iOS wording).
public enum Biometry: Sendable {
    case faceID, touchID, none

    /// The locked screens' sentence, in the app and in the AutoFill sheet.
    public var unlockSentence: String {
        switch self {
        case .faceID: "Unlock with Face ID or your passcode."
        case .touchID: "Unlock with Touch ID or your passcode."
        case .none: "Unlock with your passcode."
        }
    }
}
