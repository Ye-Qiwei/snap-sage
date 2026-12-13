import SwiftUI

/// Draws on top of the preview (or a still photo): thirds grid, the area the current suggestion is
/// about, optional detection boxes, and the green "good to shoot" frame.
struct OverlayView: View {
    let analysis: FrameAnalysis?
    let suggestion: Suggestion?
    let ready: Bool
    let showGrid: Bool
    let showDetections: Bool
    /// Upright normalized point → normalized point in this view.
    let toView: (CGPoint) -> CGPoint

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                if showGrid {
                    ThirdsGrid()
                        .stroke(Color.white.opacity(0.35), lineWidth: 0.5)
                }

                if showDetections, let a = analysis {
                    ForEach(Array(a.faces.enumerated()), id: \.offset) { item in
                        let r = rectInView(item.element.box, size)
                        Rectangle()
                            .stroke(Color.yellow, lineWidth: 1.5)
                            .frame(width: r.width, height: r.height)
                            .position(x: r.midX, y: r.midY)
                    }
                    ForEach(Array(a.animals.enumerated()), id: \.offset) { item in
                        let r = rectInView(item.element.box, size)
                        Rectangle()
                            .stroke(Color.orange, lineWidth: 1.5)
                            .frame(width: r.width, height: r.height)
                            .position(x: r.midX, y: r.midY)
                    }
                    ForEach(Array(a.bodies.enumerated()), id: \.offset) { item in
                        let person = item.element
                        ForEach(Array(person.joints.keys), id: \.self) { joint in
                            if let point = person.joints[joint] {
                                Circle()
                                    .fill(Color.cyan)
                                    .frame(width: 6, height: 6)
                                    .position(NormalizedGeometry.scaled(toView(point), to: size))
                            }
                        }
                    }
                }

                if let point = suggestion?.meterPoint, suggestion?.isCloud == true {
                    let p = NormalizedGeometry.scaled(toView(point), to: size)
                    Circle()
                        .stroke(Color.yellow, lineWidth: 2)
                        .frame(width: 44, height: 44)
                        .position(p)
                }

                if let focus = suggestion?.focusRect {
                    let r = rectInView(focus, size).insetBy(dx: -6, dy: -6)
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.white, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                        .frame(width: r.width, height: r.height)
                        .position(x: r.midX, y: r.midY)
                }

                RoundedRectangle(cornerRadius: 6)
                    .stroke(ready ? Color.green : Color.clear, lineWidth: 5)
                    .animation(.easeInOut(duration: 0.2), value: ready)
            }
        }
        .allowsHitTesting(false)
    }

    private func rectInView(_ r: CGRect, _ size: CGSize) -> CGRect {
        NormalizedGeometry.scaled(NormalizedGeometry.mapRect(r, toView), to: size)
    }
}

struct ThirdsGrid: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        for i in 1...2 {
            let x = rect.minX + rect.width * CGFloat(i) / 3
            let y = rect.minY + rect.height * CGFloat(i) / 3
            p.move(to: CGPoint(x: x, y: rect.minY))
            p.addLine(to: CGPoint(x: x, y: rect.maxY))
            p.move(to: CGPoint(x: rect.minX, y: y))
            p.addLine(to: CGPoint(x: rect.maxX, y: y))
        }
        return p
    }
}
