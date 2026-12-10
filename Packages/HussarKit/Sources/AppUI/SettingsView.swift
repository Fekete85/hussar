import SwiftUI
import L10n

public struct SettingsView: View {
    @AppStorage(L10n.overrideKey) private var language = "system"
    @AppStorage("showCoordinates") private var showCoordinates = true

    public init() {}

    public var body: some View {
        Form {
            Picker(selection: $language) {
                Text("Follow the system", bundle: .l10n).tag("system")
                Text(verbatim: "English").tag("en")
                Text(verbatim: "Magyar").tag("hu")
            } label: { Text("Language", bundle: .l10n) }
            .onChange(of: language) { _, new in
                // Menus and system dialogs follow AppleLanguages from the next launch.
                if new == "system" { UserDefaults.standard.removeObject(forKey: "AppleLanguages") }
                else { UserDefaults.standard.set([new], forKey: "AppleLanguages") }
            }
            .accessibilityIdentifier("settings-language")
            Toggle(isOn: $showCoordinates) { Text("Show coordinates", bundle: .l10n) }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .modifier(LocaleOverride(setting: language))
    }
}
