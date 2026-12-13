import SwiftUI
import UIKit

struct ContentView: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var camera = CameraController()
    @StateObject private var coach = CoachModel()
    @State private var showSettings = false
    @State private var toast: String?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 0) {
                topBar
                previewArea
                CloudStatusBar(cloud: coach.cloud)
                    .padding(.horizontal, 12)
                    .padding(.top, 6)
                zoomBar
                if settings.compareMode && settings.cloudEnabled && !coach.cloud.compare.isEmpty {
                    ComparePanel(cloud: coach.cloud)
                        .padding(.top, 8)
                }
                Spacer(minLength: 0)
                bottomBar
            }
            if let toast = toast {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.system(size: 15, weight: .semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Color.black.opacity(0.75)))
                        .foregroundColor(.white)
                        .padding(.bottom, 150)
                }
                .transition(.opacity)
                .allowsHitTesting(false)
            }
        }
        .onAppear {
            coach.cloud.settings = settings
            coach.cloud.snapshot = { completion in
                camera.requestSnapshot(completion: completion)
            }
            camera.onAnalysis = { analysis in
                coach.ingest(analysis: analysis, zoom: camera.currentZoom)
            }
            camera.start()
            ModelCatalog.shared.refreshIfStale()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: camera.start()
            case .background: camera.stop(); coach.reset()
            default: break
            }
        }
        .onChange(of: settings.primaryModelID) { _, _ in coach.cloud.keysChanged() }
        .onChange(of: settings.compareModelID) { _, _ in coach.cloud.keysChanged() }
        .sheet(isPresented: $showSettings) {
            SettingsView(cloud: coach.cloud)
                .environmentObject(settings)
        }
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack(spacing: 0) {
            SceneChips(autoScene: coach.autoScene, override: $coach.sceneOverride)
            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundColor(.white)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(settings.t(.settings))
            .padding(.trailing, 8)
        }
        .frame(height: 50)
    }

    // MARK: Preview with overlays

    private var previewArea: some View {
        ZStack {
            switch camera.status {
            case .denied:
                deniedView
            case .failed:
                Text(settings.t(.cameraFailed)).foregroundColor(.white)
            default:
                CameraPreviewView(session: camera.session) { devicePoint in
                    camera.meter(atDevicePoint: devicePoint)
                }
            }

            OverlayView(analysis: coach.analysis,
                        suggestion: coach.current,
                        ready: coach.readyToShoot,
                        showGrid: settings.showGrid,
                        showDetections: settings.showDetections,
                        toView: { point in
                            NormalizedGeometry.displayFromUpright(point, coach.analysis?.imageOrientation ?? .right)
                        })

            OrientedContainer(orientation: coach.orientation) {
                ZStack {
                    if let s = coach.current, !(s.isCloud && coach.cloud.isStale) {
                        DirectionCue(action: s.action)
                    }
                    VStack {
                        if let s = coach.current {
                            banner(for: s)
                                .transition(.opacity)
                        } else if coach.readyToShoot {
                            ReadyBadge(text: readyText)
                                .transition(.opacity)
                        }
                        Spacer()
                    }
                    .padding(12)
                    .animation(.easeInOut(duration: 0.2), value: coach.current)
                    .animation(.easeInOut(duration: 0.2), value: coach.readyToShoot)
                }
            }
        }
        .aspectRatio(3.0 / 4.0, contentMode: .fit)
        .clipped()
    }

    /// One suggestion, read-only: nothing on the shooting screen needs a tap besides the camera controls.
    /// Cloud advice also says how far the frame is from the target score.
    private func banner(for s: Suggestion) -> some View {
        let cloud = coach.cloud
        var progress: String?
        if s.isCloud, let score = cloud.advice?.score {
            progress = settings.t(.scoreTarget, ["\(score)", "\(settings.goodScore)"])
        }
        return SuggestionBanner(suggestion: s,
                                text: settings.text(s),
                                detail: s.detail,
                                counter: progress,
                                stale: s.isCloud && cloud.isStale,
                                staleLabel: settings.t(.staleHint))
    }

    private var readyText: String {
        let cloud = coach.cloud
        guard cloud.isActive, let reason = cloud.readyReason else { return settings.t(.readyToShoot) }
        let score = cloud.advice?.score.map { "\($0)" } ?? "–"
        switch reason {
        case .diminishingReturns: return settings.t(.readyPlateau, [score])
        case .modelGood, .scoreReached: return settings.t(.readyWithScore, [score])
        }
    }

    private var deniedView: some View {
        VStack(spacing: 16) {
            Text(settings.t(.cameraDenied))
                .multilineTextAlignment(.center)
                .foregroundColor(.white)
                .padding(.horizontal, 24)
            Button(settings.t(.openSettings)) {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .buttonStyle(.borderedProminent)
        }
    }

    // MARK: Zoom

    private var zoomBar: some View {
        HStack(spacing: 14) {
            ForEach(camera.zoomLevels, id: \.self) { level in
                let selected = abs(level - camera.currentZoom) < 0.01
                Button {
                    camera.setZoom(level)
                } label: {
                    Text(zoomLabel(level, selected: selected))
                        .font(.system(size: selected ? 14 : 12, weight: .bold))
                        .foregroundColor(selected ? .yellow : .white)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Color.white.opacity(0.15)))
                }
                .frame(minWidth: 44, minHeight: 44)
            }
        }
        .padding(.top, 4)
    }

    private func zoomLabel(_ level: CGFloat, selected: Bool) -> String {
        let number = level < 1 ? ".5" : String(Int(level))
        return selected ? number + "×" : number
    }

    // MARK: Shutter and camera switch

    private var bottomBar: some View {
        HStack {
            Color.clear.frame(width: 56, height: 56)
            Spacer()
            Button {
                shoot()
            } label: {
                ZStack {
                    Circle().stroke(Color.white, lineWidth: 4).frame(width: 74, height: 74)
                    Circle().fill(coach.readyToShoot ? Color.green : Color.white).frame(width: 60, height: 60)
                }
            }
            .disabled(camera.isCapturing || camera.status != .running)
            .opacity(camera.isCapturing ? 0.5 : 1)
            Spacer()
            Button {
                Haptics.tap()
                camera.switchCamera {
                    coach.cameraSwitched()
                }
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath.camera")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundColor(.white)
                    .frame(width: 56, height: 56)
                    .background(Circle().fill(Color.white.opacity(0.15)))
            }
            .accessibilityLabel(settings.t(.switchCamera))
            .disabled(camera.status != .running)
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 24)
    }

    private func shoot() {
        Haptics.tap()
        let draft = coach.makeShotDraft(settings: settings)
        camera.capturePhoto(orientation: coach.orientation, note: draft.note) { saved, assetID in
            coach.photoTaken(saved: saved, assetID: assetID, draft: draft)
            showToast(settings.t(saved ? .savedToPhotos : .saveFailed))
        }
    }

    private func showToast(_ text: String) {
        withAnimation { toast = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            withAnimation { if toast == text { toast = nil } }
        }
    }
}
