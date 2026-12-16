import AppKit
import SwiftUI

@main
struct LevisprApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var coordinator = AppCoordinator()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        MenuBarExtra {
            MenuBarPopoverView(coordinator: coordinator) {
                openDashboard()
            }
        } label: {
            Image(systemName: coordinator.status.sfSymbol)
        }
        .menuBarExtraStyle(.window)

        Window("Levispr Dashboard", id: "dashboard") {
            DashboardView(coordinator: coordinator)
        }
        .defaultSize(width: 880, height: 620)
    }

    private func openDashboard() {
        NSApp.setActivationPolicy(.regular)
        openWindow(id: "dashboard")
        NSApp.activate(ignoringOtherApps: true)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        NSApp.setActivationPolicy(.accessory)
        return false
    }
}
