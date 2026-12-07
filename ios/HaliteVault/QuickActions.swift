import SwiftUI
import UIKit

/// Home Screen quick actions (vault.md §9): "Scan a QR code" and "Search accounts". Both open
/// behind the lock: the action waits here until Accounts shows, after the unlock.
@MainActor @Observable
final class QuickActions {
    enum Action: String { case scan = "sh.halite.vault.scan", search = "sh.halite.vault.search" }

    static let shared = QuickActions()
    var pending: Action?

    /// The action, once, for Accounts to carry out.
    func take() -> Action? {
        defer { pending = nil }
        return pending
    }

    func received(_ item: UIApplicationShortcutItem) {
        pending = Action(rawValue: item.type)
    }
}

/// Hands the shortcut item to QuickActions: at launch (connection options) and while running.
final class AppDelegate: NSObject, UIApplicationDelegate {
    /// The items, set at launch: Scan only on a device with a camera.
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        var items: [UIApplicationShortcutItem] = []
        if ScannerView.available {
            items.append(UIApplicationShortcutItem(type: QuickActions.Action.scan.rawValue, localizedTitle: "Scan a QR code",
                                                   localizedSubtitle: nil, icon: UIApplicationShortcutIcon(templateImageName: "QuickActionScan")))
        }
        items.append(UIApplicationShortcutItem(type: QuickActions.Action.search.rawValue, localizedTitle: "Search accounts",
                                               localizedSubtitle: nil, icon: UIApplicationShortcutIcon(templateImageName: "QuickActionSearch")))
        application.shortcutItems = items
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let item = options.shortcutItem { MainActor.assumeIsolated { QuickActions.shared.received(item) } }
        let config = UISceneConfiguration(name: nil, sessionRole: session.role)
        config.delegateClass = SceneDelegate.self
        return config
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        QuickActions.shared.received(shortcutItem)
        completionHandler(true)
    }
}

/// When Accounts may carry out a quick action: one is pending and the app is active.
struct QuickActionMoment: Equatable {
    let action: QuickActions.Action?
    let active: Bool
}
