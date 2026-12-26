import SwiftUI
import AppKit

final class GhostLockMacDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            NSApp.windows.first?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}

@main
struct GhostLockMacApp: App {
    @NSApplicationDelegateAdaptor(GhostLockMacDelegate.self) private var appDelegate
    @StateObject private var adb = ADBService()

    var body: some Scene {
        WindowGroup {
            ContentView(adb: adb)
                .frame(minWidth: 980, minHeight: 620)
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Refresh Devices") { adb.refreshDevices() }
                    .keyboardShortcut("r", modifiers: [.command])
            }
        }
    }
}
