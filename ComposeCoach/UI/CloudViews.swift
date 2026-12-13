import SwiftUI

/// One-tap scene picker: "Auto · <detected>" plus the six scenes.
struct SceneChips: View {
    @EnvironmentObject private var settings: AppSettings
    let autoScene: SceneKind
    @Binding var override: SceneKind?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                chip(title: settings.t(.sceneAutoNow, [settings.t(autoScene.nameKey)]),
                     symbol: "wand.and.stars", selected: override == nil) {
                    override = nil
                }
                ForEach(SceneKind.allCases) { scene in
                    chip(title: settings.t(scene.nameKey), symbol: scene.symbolName, selected: override == scene) {
                        override = (override == scene) ? nil : scene
                    }
                }
            }
            .padding(.horizontal, 12)
        }
    }

    private func chip(title: String, symbol: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(Capsule().fill(selected ? Color.yellow : Color.white.opacity(0.14)))
                .foregroundColor(selected ? .black : .white)
        }
        .frame(minHeight: 44)
    }
}

/// Small read-only status line for the cloud model.
struct CloudStatusBar: View {
    @EnvironmentObject private var settings: AppSettings
    @ObservedObject var cloud: CloudCoach

    var body: some View {
        HStack(spacing: 8) {
            Label(statusText, systemImage: statusSymbol)
                .lineLimit(1)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.white.opacity(0.9))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule().fill(Color.black.opacity(0.55)))
            Spacer(minLength: 0)
        }
        .frame(minHeight: 32)
    }

    private var statusSymbol: String {
        switch cloud.status {
        case .off: return "cloud.slash"
        case .noKey: return "key"
        case .offline: return "wifi.slash"
        case .overBudget: return "creditcard"
        case .waiting: return "hand.raised"
        case .thinking: return "ellipsis.bubble"
        case .ready: return cloud.saysGood ? "checkmark.seal" : "cloud"
        case .failed: return "exclamationmark.triangle"
        }
    }

    private var statusText: String {
        switch cloud.status {
        case .off: return settings.t(.cloudOff)
        case .noKey(let p): return settings.t(.cloudNoKey, [p.displayName])
        case .offline: return settings.t(.cloudOffline)
        case .overBudget: return settings.t(.cloudOverBudget)
        case .waiting: return settings.t(.cloudWaiting)
        case .thinking(let name): return settings.t(.cloudThinking, [name])
        case .ready(let latency):
            var text = settings.t(.cloudReady, [settings.primaryModel.displayName, String(format: "%.1f", latency)])
            if let score = cloud.advice?.score {
                text += " · " + settings.t(.scoreLabel, ["\(score)"])
            }
            if cloud.saysGood { text += " · " + settings.t(.compositionGood) }
            return text
        case .failed(let reason):
            let local = " · " + settings.t(.localFallback)
            if reason == "key" { return settings.t(.cloudKeyInvalid, [settings.provider.displayName]) + local }
            return settings.t(.cloudFailed, [reason]) + local
        }
    }
}

/// Compare mode: both models' suggestion for the same frame, side by side (read-only; both are saved
/// with the photo).
struct ComparePanel: View {
    @EnvironmentObject private var settings: AppSettings
    @ObservedObject var cloud: CloudCoach

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(entries, id: \.model.id) { entry in
                column(entry)
            }
        }
        .padding(.horizontal, 12)
    }

    /// The chosen model first.
    private var entries: [CloudCoach.CompareEntry] {
        cloud.compare.values.sorted { a, _ in a.model.id == settings.primaryModelID }
    }

    private func column(_ entry: CloudCoach.CompareEntry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(entry.model.displayName)
                    .font(.system(size: 12, weight: .bold))
                    .lineLimit(1)
                Spacer()
                if let a = entry.advice {
                    Text(String(format: "%.1fs", a.latency) + (a.score.map { " · \($0)" } ?? ""))
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.6))
                }
            }
            if entry.pending {
                Text(settings.t(.comparePending))
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.6))
            } else if let error = entry.error {
                Text(error)
                    .font(.system(size: 12))
                    .foregroundColor(.orange)
                    .lineLimit(2)
            } else if let a = entry.advice {
                Text(a.good ? settings.t(.compositionGood) : (a.suggestions.first?.rawText ?? a.verdict ?? ""))
                    .font(.system(size: 12))
                    .lineLimit(3)
            }
        }
        .foregroundColor(.white)
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.08)))
    }
}

/// The model's full judgement of the current frame: score, verdict, what works, scores per
/// dimension, and every suggestion with its reason.
struct EvaluationSheet: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    let advice: CloudAdvice?

    var body: some View {
        NavigationStack {
            ScrollView {
                if let advice = advice {
                    EvaluationContent(advice: advice)
                        .padding()
                } else {
                    Text(settings.t(.noEvaluationYet))
                        .foregroundColor(.secondary)
                        .padding()
                }
            }
            .navigationTitle(settings.t(.evaluationTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(settings.t(.close)) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Shared by the camera screen's sheet and the photo check.
struct EvaluationContent: View {
    @EnvironmentObject private var settings: AppSettings
    let advice: CloudAdvice

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                if let score = advice.score {
                    Text("\(score)")
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                    Text("/10").foregroundColor(.secondary)
                }
                Spacer()
                Text(ModelCatalog.shared.model(id: advice.model)?.displayName ?? advice.model)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            if let verdict = advice.verdict {
                VStack(alignment: .leading, spacing: 4) {
                    Text(settings.t(.verdictLabel)).font(.caption).foregroundColor(.secondary)
                    Text(verdict).font(.body)
                }
            }

            if !advice.strengths.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(settings.t(.strengthsLabel)).font(.caption).foregroundColor(.secondary)
                    ForEach(advice.strengths, id: \.self) { s in
                        Label(s, systemImage: "hand.thumbsup").font(.subheadline)
                    }
                }
            }

            if !advice.dims.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(settings.t(.dimsLabel)).font(.caption).foregroundColor(.secondary)
                    ForEach(CloudAdvice.dimensionKeys, id: \.self) { key in
                        if let value = advice.dims[key] {
                            HStack(spacing: 8) {
                                Text(settings.t(CloudAdvice.dimensionName(key)))
                                    .font(.subheadline)
                                    .frame(width: 96, alignment: .leading)
                                ScoreBar(value: value)
                                Text("\(value)")
                                    .font(.subheadline.monospacedDigit())
                                    .frame(width: 16)
                            }
                        }
                    }
                }
            }

            if !advice.suggestions.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(settings.t(.problemsLabel)).font(.caption).foregroundColor(.secondary)
                    ForEach(Array(advice.suggestions.enumerated()), id: \.offset) { item in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: item.element.action.symbolName)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(settings.text(item.element))
                                if let why = item.element.detail {
                                    Text(why).font(.footnote).foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

/// Five-segment bar for a 1–5 score; the colour follows the value, and so does the number beside it.
struct ScoreBar: View {
    let value: Int

    var body: some View {
        HStack(spacing: 3) {
            ForEach(1...5, id: \.self) { i in
                RoundedRectangle(cornerRadius: 2)
                    .fill(i <= value ? color : Color.secondary.opacity(0.2))
                    .frame(height: 8)
            }
        }
    }

    private var color: Color {
        switch value {
        case ...2: return .orange
        case 3: return .yellow
        default: return .green
        }
    }
}
