import CoreGraphics
import Foundation

/// Thresholds for the stage-1 rules. All positions are normalized upright coordinates (top-left origin).
struct RuleConfig {
    var tiltMin = 1.5            // degrees: below this counts as level
    var tiltMax = 15.0           // degrees: above this is probably intentional
    var edgeMargin: CGFloat = 0.035
    var closeUpFaceHeight: CGFloat = 0.45   // tighter than this, cropping the forehead is fine
    var minFaceHeightForLight: CGFloat = 0.07
    var backlitFaceLuma = 0.30
    var backlitGap = 0.15
    var splitRatio = 1.9
    var splitMinBright = 0.18
    var splitMaxYaw = 0.4        // radians
    var overexposedFraction = 0.15
    var underexposedMean = 0.12
    var underexposedShadowFraction = 0.5
    // Scene rules
    var convergePitch = 6.0...30.0          // architecture: pitched up this much → verticals lean in
    var almostTopDownPitch = -82.0 ... -58.0  // food: between a flat lay and 45°
    var petLookDownPitch = -35.0             // pet: pointing down more than this
    var petSmallArea: CGFloat = 0.025
    var fullBodyLookDownPitch = -12.0
    var ultrawideEdgeX: CGFloat = 0.18
    var ultrawideCloseFaceHeight: CGFloat = 0.14
}

/// What the rules need to know besides the frame itself.
struct RuleContext {
    var scene: SceneKind = .portrait
    /// Zoom step as shown to the person (0.5, 1, 2).
    var zoom: CGFloat = 1
}

/// On-device checks that run on every analysed frame: level, headroom, people cut off, light on faces,
/// exposure, plus a few scene rules (leaning verticals, food angle, pets, ultra-wide distortion).
/// Pure function of the analysis, so it can be tested on still photos.
enum RuleEngine {
    static func evaluate(_ a: FrameAnalysis, context: RuleContext = RuleContext(),
                         config c: RuleConfig = RuleConfig()) -> [Suggestion] {
        var out: [Suggestion] = []
        horizon(a, c, &out)
        faceEdges(a, c, &out)
        headCut(a, c, &out)
        headroom(a, c, &out)
        limbs(a, c, &out)
        faceLight(a, c, &out)
        exposure(a, c, &out)
        sceneRules(a, context, c, &out)
        return out.sorted { $0.priority > $1.priority }
    }

    // MARK: Level

    static func horizon(_ a: FrameAnalysis, _ c: RuleConfig, _ out: inout [Suggestion]) {
        guard let t = a.tiltDegrees, abs(t) >= c.tiltMin, abs(t) <= c.tiltMax else { return }
        let degrees = String(format: "%.0f", abs(t))
        if t > 0 {
            out.append(Suggestion(id: "horizon", action: .rotateCounterclockwise, priority: 90,
                                  key: .horizonRotateCCW, args: [degrees]))
        } else {
            out.append(Suggestion(id: "horizon", action: .rotateClockwise, priority: 90,
                                  key: .horizonRotateCW, args: [degrees]))
        }
    }

    // MARK: People cut off at the left/right edge

    static func faceEdges(_ a: FrameAnalysis, _ c: RuleConfig, _ out: inout [Suggestion]) {
        for face in a.faces where face.box.height > 0.04 && face.box.width < 0.6 {
            if face.box.minX < 0.01 {
                out.append(Suggestion(id: "faceEdgeLeft", action: .panLeft, priority: 85,
                                      key: .faceCutLeft, focusRect: face.box))
                break
            }
            if face.box.maxX > 0.99 {
                out.append(Suggestion(id: "faceEdgeRight", action: .panRight, priority: 85,
                                      key: .faceCutRight, focusRect: face.box))
                break
            }
        }
    }

    // MARK: Head cut off at the top

    static func headCut(_ a: FrameAnalysis, _ c: RuleConfig, _ out: inout [Suggestion]) {
        guard let face = a.largestFace, face.box.height < c.closeUpFaceHeight else { return }
        // Vision's face box runs from the brows to the chin; the crown sits roughly 0.4 face-heights above it.
        let headTop = face.box.minY - face.box.height * 0.4
        guard headTop < -0.03 else { return }
        if face.box.maxY < 0.7 {
            out.append(Suggestion(id: "headCut", action: .aimUp, priority: 80,
                                  key: .headCutAimUp, focusRect: face.box))
        } else {
            out.append(Suggestion(id: "headCut", action: .stepBack, priority: 80,
                                  key: .headCutStepBack, focusRect: face.box))
        }
    }

    // MARK: Too much space above a half-body subject

    static func headroom(_ a: FrameAnalysis, _ c: RuleConfig, _ out: inout [Suggestion]) {
        guard let face = a.largestFace, face.box.height >= 0.06, face.box.height < c.closeUpFaceHeight else { return }
        let feetVisible = !(a.mainBody?.points([.leftAnkle, .rightAnkle]).isEmpty ?? true)
        guard !feetVisible else { return }
        let eyeLine = face.box.minY + face.box.height * 0.4
        if eyeLine > 0.5 {
            out.append(Suggestion(id: "headroom", action: .aimDown, priority: 50,
                                  key: .headroomTooMuch, focusRect: face.box))
        }
    }

    // MARK: Cropping at joints, feet or hands cut off

    static func limbs(_ a: FrameAnalysis, _ c: RuleConfig, _ out: inout [Suggestion]) {
        guard let body = a.mainBody else { return }
        let bottom = 1 - c.edgeMargin
        let ankles = body.points([.leftAnkle, .rightAnkle])
        let knees = body.points([.leftKnee, .rightKnee])

        if ankles.contains(where: { $0.y > bottom }) {
            out.append(Suggestion(id: "ankleEdge", action: .stepBack, priority: 70, key: .ankleAtEdge))
        } else if ankles.isEmpty, let lowestKnee = knees.map({ $0.y }).max() {
            if lowestKnee > 0.94 {
                out.append(Suggestion(id: "kneeEdge", action: .stepBack, priority: 66, key: .kneeAtEdge))
            } else if lowestKnee > 0.82 {
                // Knees low in the frame with no ankles: the feet are just below the bottom edge.
                out.append(Suggestion(id: "feetCut", action: .stepBack, priority: 68, key: .feetCut))
            }
        }

        let hands = body.points([.leftWrist, .rightWrist, .leftElbow, .rightElbow])
        if hands.contains(where: { $0.x < c.edgeMargin }) {
            out.append(Suggestion(id: "handEdgeLeft", action: .panLeft, priority: 60, key: .handCutLeft))
        } else if hands.contains(where: { $0.x > 1 - c.edgeMargin }) {
            out.append(Suggestion(id: "handEdgeRight", action: .panRight, priority: 60, key: .handCutRight))
        }
    }

    // MARK: Light on the main face

    static func faceLight(_ a: FrameAnalysis, _ c: RuleConfig, _ out: inout [Suggestion]) {
        guard let face = a.largestFace, face.box.height >= c.minFaceHeightForLight else { return }

        if face.meanLuma < c.backlitFaceLuma && a.meanLuma - face.meanLuma > c.backlitGap {
            out.append(Suggestion(id: "backlit", action: .meterFace, priority: 75, key: .backlitFace,
                                  focusRect: face.box, meterPoint: face.center))
            return
        }

        let bright = max(face.leftLuma, face.rightLuma)
        let dark = min(face.leftLuma, face.rightLuma)
        let facingCamera = abs(face.yaw ?? 0) < c.splitMaxYaw
        if facingCamera && bright > c.splitMinBright && bright / max(dark, 0.02) > c.splitRatio {
            if face.leftLuma > face.rightLuma {
                out.append(Suggestion(id: "splitLight", action: .subjectTurnLeft, priority: 55,
                                      key: .splitLightTurnLeft, focusRect: face.box))
            } else {
                out.append(Suggestion(id: "splitLight", action: .subjectTurnRight, priority: 55,
                                      key: .splitLightTurnRight, focusRect: face.box))
            }
        }
    }

    // MARK: Whole-frame exposure

    static func exposure(_ a: FrameAnalysis, _ c: RuleConfig, _ out: inout [Suggestion]) {
        if a.highlightFraction > c.overexposedFraction {
            out.append(Suggestion(id: "overexposed", action: .meterBright, priority: 40, key: .overexposed))
        } else if a.meanLuma < c.underexposedMean && a.shadowFraction > c.underexposedShadowFraction {
            out.append(Suggestion(id: "underexposed", action: .meterDark, priority: 35, key: .underexposed))
        }
    }

    // MARK: Scene rules

    static func sceneRules(_ a: FrameAnalysis, _ ctx: RuleContext, _ c: RuleConfig, _ out: inout [Suggestion]) {
        let pitch = a.pitchDegrees

        // Architecture: a small upward tilt makes verticals lean in (a big one is a deliberate look).
        if ctx.scene == .architecture, let p = pitch, c.convergePitch.contains(p) {
            out.append(Suggestion(id: "verticalsConverge", action: .aimDown, priority: 72,
                                  key: .verticalsConverge, args: [String(format: "%.0f", p)]))
        }

        // Food: halfway between a flat lay and 45° looks accidental.
        if ctx.scene == .food, let p = pitch, c.almostTopDownPitch.contains(p) {
            out.append(Suggestion(id: "almostTopDown", action: .raiseCamera, priority: 60, key: .almostTopDown))
        }
        if ctx.scene == .food, ctx.zoom < 0.75 {
            out.append(Suggestion(id: "ultrawideFood", action: .zoomIn, priority: 66, key: .ultrawideFood,
                                  zoomTarget: 1))
        }

        // Pets.
        if let animal = a.mainAnimal, ctx.scene == .pet || animal.area >= 0.04 {
            let box = animal.box
            if box.width * box.height < 0.5 {
                if box.minX < 0.01 && box.maxX < 0.95 {
                    out.append(Suggestion(id: "petEdge", action: .panLeft, priority: 74, key: .petCutLeft, focusRect: box))
                } else if box.maxX > 0.99 && box.minX > 0.05 {
                    out.append(Suggestion(id: "petEdge", action: .panRight, priority: 74, key: .petCutRight, focusRect: box))
                } else if box.maxY > 0.99 && box.minY > 0.05 {
                    out.append(Suggestion(id: "petEdge", action: .stepBack, priority: 74, key: .petCutBottom, focusRect: box))
                } else if box.minY < 0.01 && box.maxY < 0.95 {
                    out.append(Suggestion(id: "petEdge", action: .aimUp, priority: 74, key: .petCutTop, focusRect: box))
                }
            }
            if ctx.scene == .pet, let p = pitch, p < c.petLookDownPitch {
                out.append(Suggestion(id: "petLookDown", action: .lowerCamera, priority: 70, key: .petLookDown,
                                      focusRect: box))
            }
            if ctx.scene == .pet, animal.area < c.petSmallArea {
                out.append(Suggestion(id: "petSmall", action: .stepForward, priority: 45, key: .petSmall,
                                      focusRect: box))
            }
        }

        // Ultra-wide (0.5×) distortion on people.
        if ctx.zoom < 0.75, let face = a.largestFace, face.box.height >= 0.04 {
            if face.box.height > c.ultrawideCloseFaceHeight {
                out.append(Suggestion(id: "ultrawideClose", action: .stepBack, priority: 64, key: .ultrawideClose,
                                      focusRect: face.box, zoomTarget: 1))
            } else if face.center.x < c.ultrawideEdgeX || face.center.x > 1 - c.ultrawideEdgeX {
                out.append(Suggestion(id: "ultrawideEdge", action: .subjectMove, priority: 62, key: .ultrawideEdge,
                                      focusRect: face.box))
            }
        }

        // Full-body shot taken from eye height, looking down.
        if ctx.scene == .portrait || ctx.scene == .peopleScenery,
           let p = pitch, p < c.fullBodyLookDownPitch,
           let body = a.mainBody, !body.points([.leftAnkle, .rightAnkle]).isEmpty {
            out.append(Suggestion(id: "fullBodyLookDown", action: .lowerCamera, priority: 52, key: .fullBodyLookDown))
        }
    }
}
