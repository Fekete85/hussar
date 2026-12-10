import SwiftUI
import L10n
import BoardUI
import LocalUI
import Coach
import ServiceManagement

public struct SettingsView: View {
    @AppStorage(L10n.overrideKey) private var language = "system"
    @AppStorage("showCoordinates") private var showCoordinates = true
    @AppStorage(Sounds.enabledKey) private var sounds = true
    @AppStorage(LLMPreferences.enabledKey) private var llmEnabled = true
    @AppStorage(LLMPreferences.endpointKey) private var llmEndpoint = LLMSettings().endpoint.absoluteString
    @AppStorage(LLMPreferences.modelKey) private var llmModel = LLMSettings().model
    @State private var llmStatus: Bool?
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @AppStorage("showMenuBarExtra") private var showMenuBar = true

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
            Toggle(isOn: $sounds) { Text("Sounds", bundle: .l10n) }
            Toggle(isOn: $showMenuBar) { Text("Show Lichess games in the menu bar", bundle: .l10n) }
            Toggle(isOn: $launchAtLogin) { Text("Open at login", bundle: .l10n) }
                .onChange(of: launchAtLogin) { _, on in
                    do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
                    catch { launchAtLogin = SMAppService.mainApp.status == .enabled }
                }
            Section {
                Toggle(isOn: $llmEnabled) { Text("Friendly explanations with a local LLM (LM Studio)", bundle: .l10n) }
                TextField(text: $llmEndpoint) { Text("Server", bundle: .l10n) }
                TextField(text: $llmModel) { Text("Model", bundle: .l10n) }
                HStack {
                    Button { Task { llmStatus = await LMStudioTransport(settings: LLMPreferences.load()).check() } } label: {
                        Text("Check LM Studio", bundle: .l10n)
                    }
                    if let ok = llmStatus {
                        Label { Text(ok ? "Ready" : "Not reachable – the coach uses built-in explanations", bundle: .l10n) }
                            icon: { Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill") }
                            .foregroundStyle(ok ? .green : .orange)
                    }
                }
            } header: { Text("Coach", bundle: .l10n) } footer: {
                Text("Start LM Studio's server and load the model. Without it the coach still explains every mistake with built-in sentences.", bundle: .l10n)
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .modifier(LocaleOverride(setting: language))
    }
}
