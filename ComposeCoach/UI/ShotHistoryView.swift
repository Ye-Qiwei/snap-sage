import SwiftUI

/// Photos taken in the app with the model's score and advice at the moment of the shot.
struct ShotHistoryView: View {
    @EnvironmentObject private var settings: AppSettings
    @ObservedObject private var store = ShotStore.shared
    @State private var confirmClear = false

    var body: some View {
        List {
            Section {
                Text(settings.t(.shotHistoryHint))
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
            if store.records.isEmpty {
                Text(settings.t(.noShots))
                    .foregroundColor(.secondary)
            }
            ForEach(store.records) { record in
                NavigationLink {
                    ShotDetailView(record: record)
                        .environmentObject(settings)
                } label: {
                    row(record)
                }
            }
            if !store.records.isEmpty {
                Section {
                    Button(settings.t(.clearShots), role: .destructive) { confirmClear = true }
                }
            }
        }
        .navigationTitle(settings.t(.shotHistory))
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(settings.t(.clearShots), isPresented: $confirmClear, titleVisibility: .visible) {
            Button(settings.t(.clearShots), role: .destructive) { store.clear() }
        }
    }

    private func row(_ record: ShotRecord) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Thumbnail(image: store.image(for: record))
                .frame(width: 54, height: 72)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(record.date.formatted(date: .abbreviated, time: .shortened))
                    Spacer()
                    if let scene = SceneKind(rawValue: record.scene) {
                        Text(settings.t(scene.nameKey))
                    }
                }
                .font(.caption)
                .foregroundColor(.secondary)
                if let o = record.opinions.first {
                    Text(o.modelName + (o.score.map { " · " + settings.t(.scoreLabel, ["\($0)"]) } ?? ""))
                        .font(.subheadline.weight(.semibold))
                    Text(o.good || record.ready == true ? settings.t(.readyToShoot) : (o.suggestion ?? o.verdict ?? ""))
                        .font(.footnote)
                        .lineLimit(2)
                } else {
                    Text(settings.t(.localOnlyShot))
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

private struct Thumbnail: View {
    let image: UIImage?

    var body: some View {
        Group {
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "photo")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.secondary.opacity(0.12))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

struct ShotDetailView: View {
    @EnvironmentObject private var settings: AppSettings
    let record: ShotRecord

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let image = ShotStore.shared.image(for: record) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                HStack {
                    Text(record.date.formatted(date: .long, time: .standard))
                    Spacer()
                    Text(settings.t(record.assetID != nil ? .savedToPhotos : .saveFailed))
                }
                .font(.caption)
                .foregroundColor(.secondary)
                if !record.matchesFrame {
                    Label(settings.t(.adviceStale), systemImage: "exclamationmark.circle")
                        .font(.footnote)
                        .foregroundColor(.orange)
                }
                if record.opinions.isEmpty {
                    Text(settings.t(.localOnlyShot)).foregroundColor(.secondary)
                }
                ForEach(Array(record.opinions.enumerated()), id: \.offset) { item in
                    OpinionView(opinion: item.element)
                    Divider()
                }
                if !record.localRules.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(settings.t(.localRulesLabel)).font(.caption).foregroundColor(.secondary)
                        Text(record.localRules.joined(separator: ", "))
                            .font(.footnote.monospaced())
                    }
                }
            }
            .padding()
        }
        .navigationTitle(settings.t(.evaluationTitle))
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct OpinionView: View {
    @EnvironmentObject private var settings: AppSettings
    let opinion: ShotOpinion

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                if let score = opinion.score {
                    Text("\(score)").font(.system(size: 36, weight: .bold, design: .rounded))
                    Text("/10").foregroundColor(.secondary)
                }
                Spacer()
                Text(opinion.modelName + String(format: " · %.1fs", opinion.latency))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            if let verdict = opinion.verdict {
                VStack(alignment: .leading, spacing: 4) {
                    Text(settings.t(.verdictLabel)).font(.caption).foregroundColor(.secondary)
                    Text(verdict)
                }
            }
            if !opinion.strengths.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(settings.t(.strengthsLabel)).font(.caption).foregroundColor(.secondary)
                    ForEach(opinion.strengths, id: \.self) { s in
                        Label(s, systemImage: "hand.thumbsup").font(.subheadline)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(settings.t(.problemsLabel)).font(.caption).foregroundColor(.secondary)
                if opinion.good {
                    Label(settings.t(.compositionGood), systemImage: "checkmark.seal").foregroundColor(.green)
                } else if let tip = opinion.suggestion {
                    Text(tip)
                    if let why = opinion.why {
                        Text(why).font(.footnote).foregroundColor(.secondary)
                    }
                }
            }
            if !opinion.dims.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(settings.t(.dimsLabel)).font(.caption).foregroundColor(.secondary)
                    ForEach(CloudAdvice.dimensionKeys, id: \.self) { key in
                        if let value = opinion.dims[key] {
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
        }
    }
}
