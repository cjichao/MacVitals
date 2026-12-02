import AppKit
import SwiftUI
import UserNotifications

@main
struct MacVitalsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @AppStorage(AppPreferenceKey.menuBarReading) private var menuBarReading: MenuBarReading = .network

    var body: some Scene {
        Window("MacVitals", id: "dashboard") {
            Dashboard()
            .environment(appDelegate.monitor)
            .environment(appDelegate.alerts)
            .frame(minWidth: 1040, minHeight: 676)
            .modifier(TransparentWindowToolbar())
            .toolbar {
                if #available(macOS 26.0, *) {
                    toolbarReadouts.sharedBackgroundVisibility(.hidden)
                } else {
                    toolbarReadouts
                }
            }
        }
        .windowToolbarStyle(.unifiedCompact(showsTitle: false))
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1150, height: 700)
        Settings {
            SettingsView(monitor: appDelegate.monitor, alerts: appDelegate.alerts,
                         setRefreshInterval: appDelegate.setRefreshInterval)
        }
        .windowResizability(.contentSize)

        MenuBarExtra {
            MonitorMenu(monitor: appDelegate.monitor, alerts: appDelegate.alerts, reading: $menuBarReading)
        } label: {
            MenuBarMonitorLabel(monitor: appDelegate.monitor, reading: menuBarReading)
        }
        .menuBarExtraStyle(.window)
    }

    private var toolbarReadouts: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            TitleBarReadouts(monitor: appDelegate.monitor)
        }
    }
}

private struct TransparentWindowToolbar: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        } else {
            content.toolbarBackground(.hidden, for: .windowToolbar)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    let monitor = SystemMonitor()
    let alerts = LoadAlerts()
    private var sampling: Task<Void, Never>?
    private var processHistorySampling: Task<Void, Never>?
    private let settingsMenuID = NSUserInterfaceItemIdentifier("MacVitalsSettingsMenu")
    private var trackingMenus: Set<ObjectIdentifier> = []
    private var settingsMenuUpdatePending = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
        startSampling()
        NotificationCenter.default.addObserver(self, selector: #selector(menuDidAddItem(_:)),
                                               name: NSMenu.didAddItemNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(menuDidBeginTracking(_:)),
                                               name: NSMenu.didBeginTrackingNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(menuDidEndTracking(_:)),
                                               name: NSMenu.didEndTrackingNotification, object: nil)
        scheduleSettingsMenuUpdate()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        scheduleSettingsMenuUpdate()
    }

    @objc private func menuDidAddItem(_ notification: Notification) {
        guard let menu = notification.object as? NSMenu, menu === NSApp.mainMenu else { return }
        scheduleSettingsMenuUpdate()
    }

    @objc private func menuDidBeginTracking(_ notification: Notification) {
        guard let menu = notification.object as? NSMenu,
              menu === NSApp.mainMenu || menu.supermenu === NSApp.mainMenu
                || menu.supermenu?.supermenu === NSApp.mainMenu else { return }
        trackingMenus.insert(ObjectIdentifier(menu))
    }

    @objc private func menuDidEndTracking(_ notification: Notification) {
        guard let menu = notification.object as? NSMenu,
              trackingMenus.remove(ObjectIdentifier(menu)) != nil else { return }
        scheduleSettingsMenuUpdate()
    }

    private func scheduleSettingsMenuUpdate() {
        guard !settingsMenuUpdatePending, trackingMenus.isEmpty else { return }
        settingsMenuUpdatePending = true
        // Let AppKit finish tracking and SwiftUI finish updating before inserting a menu.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.settingsMenuUpdatePending = false
            guard self.trackingMenus.isEmpty else { return }
            self.installSettingsMenu()
        }
    }

    private func installSettingsMenu() {
        guard let menu = NSApp.mainMenu, menu.numberOfItems > 0,
              !menu.items.contains(where: { $0.identifier == settingsMenuID }) else { return }

        let item = NSMenuItem(title: "设置", action: nil, keyEquivalent: "")
        item.identifier = settingsMenuID
        item.submenu = NSMenu(title: "设置")
        item.submenu?.addItem(withTitle: "打开设置…", action: #selector(openSettingsFromMenu(_:)),
                              keyEquivalent: "").target = self
        menu.insertItem(item, at: 1)
    }

    @objc private func openSettingsFromMenu(_ sender: NSMenuItem) {
        // Forward to the standard Settings command supplied by the SwiftUI Settings scene.
        guard let appMenu = NSApp.mainMenu?.item(at: 0)?.submenu,
              let settings = appMenu.items.first(where: {
                  $0.keyEquivalent == "," && $0.keyEquivalentModifierMask == .command
              }), let action = settings.action else { return }
        NSApp.sendAction(action, to: settings.target, from: settings)
    }

    func setRefreshInterval(_ interval: RefreshInterval) {
        guard monitor.refreshInterval != interval else { return }
        monitor.setRefreshInterval(interval)
        startSampling()
    }

    private func startSampling() {
        sampling?.cancel()
        processHistorySampling?.cancel()
        sampling = Task { [monitor, alerts] in
            await monitor.run(alerts: alerts)
        }
        processHistorySampling = Task(priority: .utility) { [monitor] in
            await monitor.runProcessHistory()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        sampling?.cancel()
        processHistorySampling?.cancel()
        NotificationCenter.default.removeObserver(self)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
