import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Keep running in the menu bar when settings window is closed
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            for window in sender.windows where window.identifier?.rawValue == "main" || window.canBecomeMain {
                window.makeKeyAndOrderFront(nil)
                sender.activate(ignoringOtherApps: true)
                return true
            }
        }
        return true
    }
}

@main
struct TouchPadApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = TouchPadStore()

    var body: some Scene {
        Window("TouchPad", id: "main") {
            MainWindowView(store: store)
        }
        .windowResizability(.contentMinSize)
        .defaultSize(width: 900, height: 620)

        MenuBarExtra("TouchPad", systemImage: store.config.isEnabled ? "rectangle.and.hand.point.up.left.fill" : "rectangle.and.hand.point.up.left") {
            MenuBarView(store: store)
        }
        .menuBarExtraStyle(.menu)
    }
}
