// SPDX-License-Identifier: MIT
import AppKit
import ClipCatCore
import ServiceManagement
import UserNotifications

enum LaunchAtLogin {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    @discardableResult
    static func set(_ enabled: Bool) -> String? {
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled { try SMAppService.mainApp.register() }
            } else {
                if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}

enum SystemNotifier {
    static func requestAuthorizationIfNeeded(completion: ((Bool) -> Void)? = nil) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            DispatchQueue.main.async { completion?(granted) }
        }
    }

    static func post(title: String, body: String) {
        guard AppModel.shared.settings.bool(.showNotifications) else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { error in
            if let error {
                NSLog("ClipCat: notification delivery failed: %@", String(describing: error))
            }
        }
    }
}

/// Applies the "hide from screen capture" privacy setting to ClipCat windows.
enum WindowPrivacy {
    static func apply(to window: NSWindow?) {
        guard let window else { return }
        window.sharingType = AppModel.shared.settings.bool(.hideFromScreenCapture) ? .none : .readOnly
    }

    static func applyAll() {
        for window in NSApp.windows { apply(to: window) }
    }
}

extension Notification.Name {
    static let clipcatIgnoreNextCopy = Notification.Name("ClipCat.ignoreNextCopy")
}
