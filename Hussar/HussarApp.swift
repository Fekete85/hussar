import SwiftUI
import AppKit
import AppUI

@main
struct HussarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Settings {
            SettingsView()
        }
    }
}

/// The main window is created by AppKit at launch, so it exists even when the app starts in the
/// background (UI tests, login item) and SwiftUI would defer opening a WindowGroup window.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow?
    private let model = AppModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let host = NSHostingController(rootView: RootView(app: model))
        host.sceneBridgingOptions = [.toolbars, .title]
        let w = NSWindow(contentViewController: host)
        w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        w.title = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Hussar"
        w.setContentSize(NSSize(width: 1100, height: 780))
        w.setFrameAutosaveName("HussarMain")
        w.isReleasedWhenClosed = false
        w.identifier = NSUserInterfaceItemIdentifier("main-window")
        w.center()
        w.makeKeyAndOrderFront(nil)
        window = w
        NSApp.activate()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { window?.makeKeyAndOrderFront(nil) }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
