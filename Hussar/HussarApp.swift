import SwiftUI
import AppKit
import AppUI
import OnlineUI

@main
struct HussarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @AppStorage("showMenuBarExtra") private var showMenuBar = true

    var body: some Scene {
        Settings {
            SettingsView()
        }
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button(String(localized: "About Hussar")) { AppDelegate.showAbout() }
            }
        }
        MenuBarExtra(isInserted: $showMenuBar) {
            MenuBarContent(app: delegate.model)
        } label: {
            MenuBarLabel(app: delegate.model)
        }
    }
}

/// The main window is created by AppKit at launch, so it exists even when the app starts in the
/// background (UI tests, login item) and SwiftUI would defer opening a WindowGroup window.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow?
    let model = AppModel()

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
        if !ProcessInfo.processInfo.arguments.contains("-uitest") { OnlineController.requestNotificationPermission() }
    }

    /// About panel with the licence and the source link (AGPL-3.0 §13: offer the source).
    static func showAbout() {
        let text = """
        Free software under the GNU AGPL v3.0.
        Source code: https://github.com/Fekete85/hussar
        Stockfish 19 (GPL-3.0) · Maia-3 (AGPL-3.0, CSSLab) · chesskit-swift (MIT) · Lichess puzzles and openings (CC0).
        Details: THIRD_PARTY_NOTICES.md in the app bundle.
        """
        let credits = NSMutableAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor])
        if let r = text.range(of: "https://github.com/Fekete85/hussar") {
            credits.addAttribute(.link, value: URL(string: "https://github.com/Fekete85/hussar")!, range: NSRange(r, in: text))
        }
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
        NSApp.activate()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { window?.makeKeyAndOrderFront(nil) }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
