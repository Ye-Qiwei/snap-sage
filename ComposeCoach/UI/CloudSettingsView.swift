import SwiftUI

/// Cloud advice settings: which model (and, in compare mode, which second model), API keys (keychain),
/// the model list, monthly cap and usage.
struct CloudSettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @ObservedObject var cloud: CloudCoach
    @ObservedObject private var keys = APIKeys.shared
    @ObservedObject private var usage = UsageStore.shared
    @ObservedObject private var catalog = ModelCatalog.shared
    @State private var drafts: [LLMProviderID: String] = [:]
    @State private var testResult: [LLMProviderID: String] = [:]
    @State private var testing: Set<LLMProviderID> = []

    var body: some View {
        Form {
            Section {
                Toggle(settings.t(.cloudEnabled), isOn: $settings.cloudEnabled)
                Text(settings.t(.cloudHint))
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }

            modelSection
            modelListSection

            ForEach(LLMProviderID.allCases) { provider in
                keySection(provider)
            }

            Section(settings.t(.usageSection)) {
                ForEach(LLMProviderID.allCases) { provider in
                    let u = usage.usage(for: provider)
                    HStack {
                        Text(provider.displayName)
                        Spacer()
                        Text(settings.t(.usageLine, ["\(u.requests)",
                                                      String(format: "%.3f", u.costUSD),
                                                      String(format: "%.1f", u.averageLatency)]))
                            .foregroundColor(.secondary)
                            .font(.footnote)
                    }
                }
                Text(settings.t(.usageTotal, [String(format: "%.3f", usage.current.costUSD),
                                              String(format: "%.0f", settings.monthlyBudgetUSD)]))
                    .font(.footnote)
                Stepper(settings.t(.budgetLabel, [String(format: "%.0f", settings.monthlyBudgetUSD)]),
                        value: $settings.monthlyBudgetUSD, in: 1...50, step: 1)
                Button(settings.t(.resetUsage), role: .destructive) {
                    usage.reset()
                }
            }

            Section {
                Text(settings.t(.cardsLoaded, ["\(RuleCardStore.shared.totalCount)"]))
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
        }
        .navigationTitle(settings.t(.cloudSettings))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if catalog.model(id: settings.primaryModelID) == nil {
                settings.primaryModelID = LLMModel.claudeHaiku.id
            }
            catalog.refreshIfStale()
        }
    }

    // MARK: Models

    private var modelSection: some View {
        Section {
            modelPicker(settings.t(.primaryModel), selection: $settings.primaryModelID, excluding: nil)
            modelInfo(settings.primaryModel)

            Stepper(settings.t(.goodScoreLabel, ["\(settings.goodScore)"]), value: $settings.goodScore, in: 5...9)
            Text(settings.t(.goodScoreHint))
                .font(.footnote)
                .foregroundColor(.secondary)

            Toggle(settings.t(.compareMode), isOn: $settings.compareMode)
            if settings.compareMode {
                modelPicker(settings.t(.compareModelLabel), selection: $settings.compareModelID,
                            excluding: settings.primaryModelID)
                if let second = catalog.model(id: settings.compareModelID), second.id != settings.primaryModelID {
                    modelInfo(second)
                }
                Text(settings.t(.compareHint))
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
        } footer: {
            Text(settings.t(.modelsHint))
        }
    }

    private func modelPicker(_ title: String, selection: Binding<String>, excluding: String?) -> some View {
        Picker(title, selection: selection) {
            ForEach(LLMProviderID.allCases) { provider in
                Section(provider.displayName) {
                    ForEach(catalog.models(for: provider).filter { $0.id != excluding }) { model in
                        Text(label(model)).tag(model.id)
                    }
                }
            }
        }
        .pickerStyle(.navigationLink)
    }

    private func label(_ model: LLMModel) -> String {
        keys.has(model.provider) ? model.displayName : "\(model.displayName) · \(settings.t(.noKeyShort))"
    }

    @ViewBuilder
    private func modelInfo(_ model: LLMModel) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(model.id)
                .font(.caption.monospaced())
            Text(priceText(model))
            if model.imageInput == nil {
                Text(settings.t(.imageUnknown))
                    .foregroundColor(.orange)
            }
        }
        .font(.footnote)
        .foregroundColor(.secondary)
    }

    private func priceText(_ model: LLMModel) -> String {
        guard let p = model.price else { return settings.t(.priceUnknown) }
        let args = [Self.dollars(p.price.input), Self.dollars(p.price.output)]
        return settings.t(p.exact ? .priceExact : .priceEstimated, args)
    }

    private static func dollars(_ v: Double) -> String {
        v < 1 ? String(format: "%.2f", v) : String(format: "%.0f", v)
    }

    private var modelListSection: some View {
        Section {
            Button(settings.t(.refreshModels)) { catalog.refresh() }
                .disabled(catalog.refreshing || !LLMProviderID.allCases.contains(where: { keys.has($0) }))
            Group {
                if catalog.refreshing {
                    Text(settings.t(.modelsRefreshing))
                } else if let error = catalog.lastError {
                    Text(settings.t(.modelsRefreshFailed, [error])).foregroundColor(.orange)
                } else if let date = catalog.lastRefresh {
                    Text(settings.t(.modelsUpdated, [date.formatted(date: .abbreviated, time: .shortened)]))
                } else {
                    Text(settings.t(.modelsNeverUpdated))
                }
            }
            .font(.footnote)
            .foregroundColor(.secondary)
        }
    }

    // MARK: Keys

    @ViewBuilder
    private func keySection(_ provider: LLMProviderID) -> some View {
        Section {
            HStack {
                Text(settings.t(.apiKeyFor, [provider.displayName]))
                Spacer()
                Text(keys.hints[provider].map { settings.t(.keySaved, [$0]) } ?? settings.t(.keyNotSet))
                    .foregroundColor(.secondary)
                    .font(.footnote)
            }
            SecureField(settings.t(.keyPlaceholder), text: Binding(
                get: { drafts[provider] ?? "" },
                set: { drafts[provider] = $0 }))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            HStack {
                Button(settings.t(.save)) {
                    if keys.save(drafts[provider] ?? "", for: provider) {
                        drafts[provider] = ""
                        testResult[provider] = nil
                        cloud.keysChanged()
                        catalog.refresh()
                    }
                }
                .disabled((drafts[provider] ?? "").trimmingCharacters(in: .whitespaces).isEmpty)
                Spacer()
                if keys.has(provider) {
                    Button(settings.t(.testConnection)) { test(provider) }
                        .disabled(testing.contains(provider))
                    Spacer()
                    Button(settings.t(.delete), role: .destructive) {
                        keys.delete(provider)
                        testResult[provider] = nil
                        cloud.keysChanged()
                    }
                }
            }
            .buttonStyle(.borderless)
            if testing.contains(provider) {
                Text(settings.t(.testing)).font(.footnote).foregroundColor(.secondary)
            } else if let result = testResult[provider] {
                Text(result).font(.footnote).foregroundColor(.secondary)
            }
            Link(settings.t(.getKey), destination: provider.consoleURL)
                .font(.footnote)
        } footer: {
            if provider == LLMProviderID.allCases.last {
                Text(settings.t(.keyNote))
            }
        }
    }

    /// The model a key test uses: the chosen model if it is this provider's, otherwise its first model.
    private func testModel(for provider: LLMProviderID) -> LLMModel {
        if settings.primaryModel.provider == provider { return settings.primaryModel }
        if let second = catalog.model(id: settings.compareModelID), second.provider == provider { return second }
        return catalog.models(for: provider).first ?? .claudeHaiku
    }

    /// Sends a tiny text-only request to check the key and the endpoint.
    private func test(_ provider: LLMProviderID) {
        guard let key = keys.key(for: provider) else { return }
        testing.insert(provider)
        let request = LLMRequest(model: testModel(for: provider),
                                 system: "Reply with the single word OK.",
                                 imageJPEG: nil,
                                 userText: "ping",
                                 maxTokens: 16)
        Task { @MainActor in
            do {
                let response = try await LLMClient.shared.send(request, apiKey: key)
                usage.record(provider: provider, usage: response.usage, cost: response.costUSD,
                             latency: response.latency, ok: true)
                testResult[provider] = settings.t(.testOK, [String(format: "%.1f", response.latency)]) + " · " + request.model.displayName
            } catch {
                testResult[provider] = settings.t(.testFailed, [CloudCoach.describe(error)])
            }
            testing.remove(provider)
        }
    }
}
