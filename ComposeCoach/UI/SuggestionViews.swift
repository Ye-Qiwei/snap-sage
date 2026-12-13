import SwiftUI

/// Lays its content out in the frame of the person holding the phone: rotated and resized so that,
/// in landscape, "top" is the side that is up for them. The UI itself stays portrait.
struct OrientedContainer<Content: View>: View {
    let orientation: PhysicalOrientation
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { geo in
            let swap = orientation.isLandscape
            let width = swap ? geo.size.height : geo.size.width
            let height = swap ? geo.size.width : geo.size.height
            content()
                .frame(width: width, height: height)
                .rotationEffect(.degrees(orientation.uiRotationDegrees))
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
                .animation(.easeInOut(duration: 0.25), value: orientation)
        }
    }
}

/// The one-line suggestion at the top of the frame. Cloud advice adds a reason line, a counter when
/// there are several tips (tap for the next one), and is dimmed once the framing has moved on.
struct SuggestionBanner: View {
    let suggestion: Suggestion
    let text: String
    var detail: String? = nil
    var counter: String? = nil
    var stale = false
    var staleLabel: String? = nil
    /// Button on the right (meter here, switch zoom).
    var actionTitle: String? = nil
    var onAction: (() -> Void)? = nil
    var onTap: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: suggestion.action.symbolName)
                    .font(.system(size: 22, weight: .semibold))
                    .frame(width: 30, height: 30)
                if suggestion.isCloud {
                    Image(systemName: "cloud.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.cyan)
                        .offset(x: 6, y: -4)
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                if stale, let staleLabel = staleLabel {
                    Text(staleLabel)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white.opacity(0.7))
                }
                Text(text)
                    .font(.system(size: 16, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                if let detail = detail {
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.75))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let counter = counter {
                    Text(counter)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.white.opacity(0.6))
                }
            }
            Spacer(minLength: 0)
            if let actionTitle = actionTitle, let onAction = onAction {
                Button(action: onAction) {
                    Text(actionTitle)
                        .font(.system(size: 15, weight: .bold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Color.yellow))
                        .foregroundColor(.black)
                }
                .frame(minHeight: 44)
            }
        }
        .foregroundColor(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(0.62)))
        .opacity(stale ? 0.6 : 1)
        .allowsHitTesting(false)
    }
}

/// "Good to shoot" pill.
struct ReadyBadge: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "checkmark.circle.fill")
            .font(.system(size: 15, weight: .bold))
            .foregroundColor(.black)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Capsule().fill(Color.green))
    }
}

/// Large translucent arrow at the edge the camera should move toward.
struct DirectionCue: View {
    let action: SuggestionAction

    var body: some View {
        GeometryReader { geo in
            if let cue = placement(in: geo.size) {
                Image(systemName: cue.symbol)
                    .font(.system(size: 52, weight: .bold))
                    .foregroundColor(.white.opacity(0.85))
                    .shadow(color: .black.opacity(0.6), radius: 4)
                    .position(cue.point)
            }
        }
        .allowsHitTesting(false)
    }

    private func placement(in size: CGSize) -> (symbol: String, point: CGPoint)? {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let left = CGPoint(x: 36, y: size.height / 2)
        let right = CGPoint(x: size.width - 36, y: size.height / 2)
        let top = CGPoint(x: size.width / 2, y: 130)
        let bottom = CGPoint(x: size.width / 2, y: size.height - 40)
        switch action {
        case .panLeft, .moveLeft: return ("chevron.left", left)
        case .panRight, .moveRight: return ("chevron.right", right)
        case .aimUp: return ("chevron.up", top)
        case .aimDown: return ("chevron.down", bottom)
        case .raiseCamera: return ("arrow.up.to.line", top)
        case .lowerCamera: return ("arrow.down.to.line", bottom)
        case .rotateClockwise: return ("arrow.clockwise", center)
        case .rotateCounterclockwise: return ("arrow.counterclockwise", center)
        case .stepBack: return ("arrow.up.left.and.arrow.down.right", center)
        case .stepForward: return ("arrow.down.right.and.arrow.up.left", center)
        default: return nil
        }
    }
}
