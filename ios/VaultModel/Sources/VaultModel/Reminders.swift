import Foundation

/// The backup reminder's state (DM9), kept outside the vault so a locked app can decide whether
/// to remind: no names, only whether and how many. The same fields as on Android.
public struct ReminderState: Equatable, Codable, Sendable {
    public var enabled = true
    /// When the last backup was saved; nil = never.
    public var lastBackupAt: Date?
    /// The account ids in that backup.
    public var backedUp: Set<UInt64> = []
    /// Accounts changed since the last backup (any change marks it, even a rename or a delete).
    public var changed = false
    /// Accounts not in the last backup.
    public var notBackedUp = 0
    /// When the last reminder was shown; nil = never.
    public var lastRemindedAt: Date?
    /// Whether the notification permission was asked about (once, after the first backup).
    public var askedNotifications = false

    public init() {}

    static let month: TimeInterval = 30 * 24 * 60 * 60

    /// When the next reminder may show: a month after the last backup and a month after the last
    /// reminder, while there are changes to back up; nil = none. It doesn't depend on the time
    /// now, so it changes only when the state does.
    public var next: Date? {
        guard enabled, changed, let last = lastBackupAt else { return nil }
        return max(last.addingTimeInterval(Self.month), (lastRemindedAt ?? .distantPast).addingTimeInterval(Self.month))
    }

    /// Whether a reminder is due at `now`: at most once a month, only for changes, only after a first backup.
    public func due(at now: Date) -> Bool {
        guard enabled, changed, let last = lastBackupAt else { return false }
        return now.timeIntervalSince(last) >= Self.month && now.timeIntervalSince(lastRemindedAt ?? .distantPast) >= Self.month
    }
}

/// The scheduled backup reminder (vault.md §9): when, and what it says.
public struct ReminderPlan: Equatable, Sendable {
    public static let title = "Back up Halite Vault"
    public let date: Date
    /// "2 accounts aren't in your backup yet." / "1 account isn't…" / "Recent changes aren't…"
    public let body: String
}

public protocol ReminderStore: AnyObject {
    func load() -> ReminderState
    func save(_ state: ReminderState)
}

/// In memory (tests, previews).
public final class MemoryReminderStore: ReminderStore {
    private var state = ReminderState()
    public init() {}
    public func load() -> ReminderState { state }
    public func save(_ state: ReminderState) { self.state = state }
}

/// Kept in UserDefaults: not secrets, and the locked app reads it.
public final class DefaultsReminderStore: ReminderStore {
    private let defaults: UserDefaults
    private let key = "backup-reminder"
    public init(_ defaults: UserDefaults = .standard) { self.defaults = defaults }
    public func load() -> ReminderState {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(ReminderState.self, from: $0) } ?? ReminderState()
    }
    public func save(_ state: ReminderState) {
        if let d = try? JSONEncoder().encode(state) { defaults.set(d, forKey: key) }
    }
}
