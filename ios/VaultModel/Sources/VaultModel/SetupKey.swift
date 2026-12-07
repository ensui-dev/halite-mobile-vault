import Foundation

/// A setup key typed by hand ("Enter a setup key"), as the setup link a QR code would hold, so
/// it's added through the same checked path as a scanned or pasted link. Spaces and dashes are
/// ignored and letters may be any case (services print keys in groups); the key is Base32.
/// The same rules as the Android app's SetupKey.
public enum SetupKey {
    /// The code settings under "More options" (vault.md §3): pre-set to what almost every service uses.
    public struct Options: Equatable, Sendable {
        public var digits: Int
        public var period: Int
        public var algorithm: Algorithm

        public init(digits: Int = 6, period: Int = 30, algorithm: Algorithm = .sha1) {
            self.digits = digits
            self.period = period
            self.algorithm = algorithm
        }

        /// The collapsed row's summary: "6 digits, every 30 s, SHA-1".
        public var summary: String { "\(digits) digits, every \(period) s, \(algorithm.label)" }

        /// The link's parameters for what differs from the defaults ("" when nothing does).
        var parameters: String {
            var s = ""
            if digits != 6 { s += "&digits=\(digits)" }
            if period != 30 { s += "&period=\(period)" }
            if algorithm != .sha1 { s += "&algorithm=\(algorithm.parameter)" }
            return s
        }

        public static let digitChoices = [6, 8]
        public static let periodChoices = [30, 60]
    }

    /// The algorithms the core makes codes with, as the screen names them and as the link does.
    public enum Algorithm: String, CaseIterable, Sendable {
        case sha1, sha256, sha512

        public var label: String {
            switch self {
            case .sha1: "SHA-1"
            case .sha256: "SHA-256"
            case .sha512: "SHA-512"
            }
        }

        var parameter: String { label.replacingOccurrences(of: "-", with: "") }
    }

    /// The key without spaces, dashes or padding, upper case; nil if it can't be a setup key.
    public static func normalise(_ key: String) -> String? {
        var k = key.filter { !$0.isWhitespace && $0 != "-" }.uppercased()
        while k.hasSuffix("=") { k.removeLast() }
        guard !k.isEmpty, k.allSatisfy({ ("A"..."Z").contains($0) || ("2"..."7").contains($0) }) else { return nil }
        return k
    }

    /// The setup link for [service] and [account] with [key] and [options], or nil if the key isn't one.
    public static func link(service: String, account: String, key: String, options: Options = Options()) -> String? {
        guard let secret = normalise(key) else { return nil }
        let s = service.trimmingCharacters(in: .whitespaces)
        let a = account.trimmingCharacters(in: .whitespaces)
        let label = s.isEmpty ? enc(a) : "\(enc(s)):\(enc(a))"
        let issuer = s.isEmpty ? "" : "&issuer=\(enc(s))"
        return "otpauth://totp/\(label)?secret=\(secret)\(issuer)\(options.parameters)"
    }

    /// Percent-encoding as Android's URLEncoder with spaces as %20: only letters, digits and
    /// `.-*_` stay as they are.
    private static func enc(_ text: String) -> String {
        var allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        allowed.insert(charactersIn: ".-*_")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }
}
