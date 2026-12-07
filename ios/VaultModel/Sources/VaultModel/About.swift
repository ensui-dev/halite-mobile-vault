import Foundation

/// Settings › About (vault.md §8): "Halite Vault 0.2.0 (2)", the supporting line "Core 0.3.4",
/// and both in one line for Copy, for bug reports.
public struct About: Equatable, Sendable {
    public let title: String
    public let core: String

    public init(version: String, build: String, core: String) {
        title = "Halite Vault \(version) (\(build))"
        self.core = "Core \(core)"
    }

    /// From the app's Info.plist: the shared VERSION file's two values, and the core's.
    public init(info: [String: Any]?) {
        self.init(version: info?["CFBundleShortVersionString"] as? String ?? "?",
                  build: info?["CFBundleVersion"] as? String ?? "?",
                  core: info?["HaliteCoreVersion"] as? String ?? "?")
    }

    /// "Halite Vault 0.2.0 (2) · Core 0.3.4"
    public var copyText: String { "\(title) · \(core)" }
}
