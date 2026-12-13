import PhotosUI
import SwiftUI

/// Runs the same rules on a photo from the library, and can ask the cloud model about it: a way to try
/// the advice without going out to shoot, and the start of the stage-4 test set.
struct ImageCheckView: View {
    @EnvironmentObject private var settings: AppSettings
    @ObservedObject private var keys = APIKeys.shared
    @State private var item: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var analysis: FrameAnalysis?
    @State private var scene: SceneKind = .portrait
    @State private var suggestions: [Suggestion] = []
    @State private var isAnalyzing = false
    @State private var cloudAdvice: CloudAdvice?
    @State private var cloudError: String?
    @State private var cloudBusy = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(settings.t(.imageCheckHint))
                    .font(.footnote)
                    .foregroundColor(.secondary)

                PhotosPicker(selection: $item, matching: .images) {
                    Label(settings.t(.pickPhoto), systemImage: "photo.on.rectangle")
                }
                .buttonStyle(.borderedProminent)

                if let image = image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(image.size, contentMode: .fit)
                        .overlay(
                            OverlayView(analysis: analysis,
                                        suggestion: cloudAdvice?.suggestions.first ?? suggestions.first,
                                        ready: false,
                                        showGrid: settings.showGrid,
                                        showDetections: true,
                                        toView: { $0 })
                        )
                        .cornerRadius(8)
                }

                if isAnalyzing {
                    ProgressView(settings.t(.analyzing))
                } else if let analysis = analysis {
                    resultList(analysis)
                    cloudSection
                }
            }
            .padding()
        }
        .navigationTitle(settings.t(.imageCheck))
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: item) { _, newItem in
            guard let newItem = newItem else { return }
            load(newItem)
        }
    }

    @ViewBuilder
    private func resultList(_ analysis: FrameAnalysis) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 16) {
                Picker(settings.t(.sceneDetected, [settings.t(scene.nameKey)]), selection: $scene) {
                    ForEach(SceneKind.allCases) { s in
                        Text(settings.t(s.nameKey)).tag(s)
                    }
                }
                .pickerStyle(.menu)
                Text(settings.t(.facesDetected, ["\(analysis.faces.count)"]))
                if let tilt = analysis.tiltDegrees {
                    Text(settings.t(.tiltLabel, [String(format: "%.1f", tilt)]))
                }
            }
            .font(.footnote)
            .foregroundColor(.secondary)

            if suggestions.isEmpty {
                Label(settings.t(.noIssues), systemImage: "checkmark.circle")
                    .foregroundColor(.green)
            } else {
                Text(settings.t(.suggestionsFound, ["\(suggestions.count)"]))
                    .font(.headline)
                ForEach(Array(suggestions.enumerated()), id: \.offset) { item in
                    suggestionRow(item.element)
                }
            }
        }
        .onChange(of: scene) { _, newScene in
            suggestions = RuleEngine.evaluate(analysis, context: RuleContext(scene: newScene, zoom: 1))
            cloudAdvice = nil
            cloudError = nil
        }
    }

    @ViewBuilder
    private var cloudSection: some View {
        let provider = settings.primaryModel.provider
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            if keys.has(provider) {
                Button {
                    askCloud(provider)
                } label: {
                    Label(settings.t(.askCloudPhoto, [settings.primaryModel.displayName]), systemImage: "cloud")
                }
                .buttonStyle(.bordered)
                .disabled(cloudBusy)
            } else {
                Text(settings.t(.noKeyForCheck, [provider.displayName]))
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
            if cloudBusy {
                ProgressView(settings.t(.cloudThinking, [settings.primaryModel.displayName]))
            }
            if let error = cloudError {
                Text(settings.t(.cloudFailed, [error]))
                    .font(.footnote)
                    .foregroundColor(.orange)
            }
            if let advice = cloudAdvice {
                HStack {
                    Text(settings.t(.cloudResults, [settings.primaryModel.displayName]))
                        .font(.headline)
                    Spacer()
                    Text(String(format: "%.1fs · $%.4f", advice.latency, advice.costUSD))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                if advice.suggestions.isEmpty {
                    Label(settings.t(.compositionGood), systemImage: "checkmark.seal")
                        .foregroundColor(.green)
                }
                EvaluationContent(advice: advice)
            }
        }
    }

    private func suggestionRow(_ s: Suggestion) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: s.action.symbolName)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(settings.text(s))
                if let detail = s.detail {
                    Text(detail)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                Text("\(s.id) · P\(s.priority)")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
    }

    private func load(_ item: PhotosPickerItem) {
        isAnalyzing = true
        analysis = nil
        suggestions = []
        cloudAdvice = nil
        cloudError = nil
        Task {
            let data = try? await item.loadTransferable(type: Data.self)
            let picked = data.flatMap { UIImage(data: $0) }
            let result: (FrameAnalysis?, SceneKind, [Suggestion]) = await Task.detached(priority: .userInitiated) {
                guard let picked = picked, let a = FrameAnalyzer().analyze(image: picked) else {
                    return (nil, SceneKind.portrait, [])
                }
                let scene = SceneClassifier.bestScene(a) ?? .portrait
                return (a, scene, RuleEngine.evaluate(a, context: RuleContext(scene: scene, zoom: 1)))
            }.value
            await MainActor.run {
                image = picked
                analysis = result.0
                scene = result.1
                suggestions = result.2
                isAnalyzing = false
            }
        }
    }

    private func askCloud(_ provider: LLMProviderID) {
        guard let image = image, let analysis = analysis, let key = keys.key(for: provider),
              let jpeg = Self.jpeg(image, maxLongEdge: 1024) else { return }
        cloudBusy = true
        cloudError = nil
        let model = settings.primaryModel
        let request = LLMRequest(model: model,
                                 system: CloudPrompt.system(for: scene),
                                 imageJPEG: jpeg,
                                 userText: CloudPrompt.user(analysis: analysis, scene: scene, sceneIsManual: true,
                                                            zoom: 1, localSuggestions: suggestions,
                                                            language: settings.language,
                                                            targetScore: settings.goodScore))
        Task { @MainActor in
            do {
                let response = try await LLMClient.shared.send(request, apiKey: key)
                UsageStore.shared.record(provider: provider, usage: response.usage, cost: response.costUSD,
                                         latency: response.latency, ok: true)
                if let advice = CloudAdvice.parse(response.text, provider: provider, model: model.id, zoom: 1,
                                                  latency: response.latency, cost: response.costUSD) {
                    cloudAdvice = advice
                    SuggestionLog.shared.record("photo_check_cloud", [
                        "provider": provider.rawValue, "scene": scene.rawValue,
                        "score": advice.score ?? -1, "cards": advice.suggestions.map { $0.id },
                        "latency": (response.latency * 100).rounded() / 100,
                    ])
                } else {
                    cloudError = "format"
                }
            } catch {
                UsageStore.shared.record(provider: provider, usage: LLMUsage(), cost: 0, latency: 0, ok: false)
                cloudError = CloudCoach.describe(error)
            }
            cloudBusy = false
        }
    }

    /// Upright JPEG, long edge at most `maxLongEdge`.
    private static func jpeg(_ image: UIImage, maxLongEdge: CGFloat) -> Data? {
        let longEdge = max(image.size.width, image.size.height)
        let scale = min(1, maxLongEdge / max(longEdge, 1))
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: 0.75)
    }
}
