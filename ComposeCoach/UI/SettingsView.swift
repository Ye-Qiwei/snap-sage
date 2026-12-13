import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @ObservedObject var cloud: CloudCoach
    @Environment(\.dismiss) private var dismiss
    @State private var logCleared = false

    var body: some View {
        NavigationStack {
            Form {
                Section(settings.t(.language)) {
                    Picker(settings.t(.language), selection: $settings.language) {
                        ForEach(AppLanguage.allCases) { lang in
                            Text(lang.displayName).tag(lang)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section(settings.t(.cloudSection)) {
                    NavigationLink(settings.t(.cloudSettings)) {
                        CloudSettingsView(cloud: cloud)
                            .environmentObject(settings)
                    }
                    NavigationLink(settings.t(.shotHistory)) {
                        ShotHistoryView()
                            .environmentObject(settings)
                    }
                }

                Section(settings.t(.displaySection)) {
                    Toggle(settings.t(.showGrid), isOn: $settings.showGrid)
                    Toggle(settings.t(.showDetections), isOn: $settings.showDetections)
                }

                Section(settings.t(.toolsSection)) {
                    NavigationLink(settings.t(.imageCheck)) {
                        ImageCheckView()
                            .environmentObject(settings)
                    }
                }

                Section(settings.t(.dataSection)) {
                    Button(settings.t(.clearLog), role: .destructive) {
                        SuggestionLog.shared.clear {
                            logCleared = true
                        }
                    }
                    if logCleared {
                        Text(settings.t(.logCleared))
                            .foregroundColor(.secondary)
                    }
                }

                Section {
                    HStack {
                        Text(settings.t(.version))
                        Spacer()
                        Text(Self.versionString)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle(settings.t(.settings))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(settings.t(.close)) { dismiss() }
                }
            }
        }
    }

    private static var versionString: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
}
