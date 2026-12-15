import SwiftUI

@main
@MainActor
struct MirandroApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = MirandroStore()
    @AppStorage("showMenuBarIcon") private var showMenuBarIcon = true

    init() {
        AppFonts.registerBundledFonts()
    }

    var body: some Scene {
        WindowGroup("Mirandro", id: "main") {
            ContentView()
                .environmentObject(store)
                .task {
                    appDelegate.store = store
                    store.startPolling()
                }
        }
        .defaultSize(width: 416, height: 624)
        .windowResizability(.contentSize)

        MenuBarExtra("Mirandro", systemImage: store.menuBarSymbol, isInserted: $showMenuBarIcon) {
            MenuBarView()
                .environmentObject(store)
                .task {
                    appDelegate.store = store
                    store.startPolling()
                }
        }
        .menuBarExtraStyle(.menu)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var store: MirandroStore? {
        didSet { deliverPendingURLs() }
    }
    private var pendingURLs: [URL] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if let store {
            for url in urls { store.handleIncomingURL(url) }
        } else {
            // Custom URLs may arrive before SwiftUI has attached the store.
            pendingURLs.append(contentsOf: urls)
        }
    }

    private func deliverPendingURLs() {
        guard let store, !pendingURLs.isEmpty else { return }
        let urls = pendingURLs
        pendingURLs.removeAll()
        for url in urls { store.handleIncomingURL(url) }
    }

    /// Closing the window leaves the Menu Bar controller alive. Cmd+Q terminates
    /// only this launcher; the detached scrcpy process is deliberately preserved.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        store?.handleApplicationWillQuit()
        MirandroEngine.shutdownManagedAdbServer()
    }

    func applicationShouldHandleReopen(
        _ sender: NSApplication,
        hasVisibleWindows flag: Bool
    ) -> Bool {
        if !flag {
            NSApp.windows.first?.makeKeyAndOrderFront(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
        return true
    }
}
