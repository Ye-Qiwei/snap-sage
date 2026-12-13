import CoreGraphics
import Foundation

/// Works out the scene from what the on-device detectors see: people and their size, cats and dogs,
/// Vision's scene labels, and where the camera points. Holds a little state so the scene does not
/// flicker: a new scene has to win for `switchDelay` seconds before it takes over.
final class SceneClassifier {
    private(set) var current: SceneKind = .portrait
    private var candidate: SceneKind?
    private var candidateSince: TimeInterval = 0
    var switchDelay: TimeInterval = 1.0

    func reset(to scene: SceneKind = .portrait) {
        current = scene
        candidate = nil
    }

    /// Call once per analysed frame.
    func update(_ a: FrameAnalysis, now: TimeInterval) -> SceneKind {
        let best = Self.bestScene(a) ?? current
        if best == current {
            candidate = nil
        } else if candidate != best {
            candidate = best
            candidateSince = now
        } else if now - candidateSince >= switchDelay {
            current = best
            candidate = nil
        }
        return current
    }

    /// Scores every scene and returns the winner, or nil when nothing is clear.
    static func bestScene(_ a: FrameAnalysis) -> SceneKind? {
        let scores = scores(a)
        guard let top = scores.max(by: { $0.value < $1.value }), top.value >= 0.45 else { return nil }
        return top.key
    }

    static func scores(_ a: FrameAnalysis) -> [SceneKind: Double] {
        var s: [SceneKind: Double] = [:]
        for scene in SceneKind.allCases { s[scene] = 0 }

        // The selfie camera is always a portrait.
        if a.cameraPosition == .front {
            s[.portrait] = 10
            return s
        }

        // Cats and dogs.
        if let animal = a.mainAnimal, animal.confidence >= 0.5, animal.area >= 0.01 {
            s[.pet, default: 0] += 3 + Double(animal.area) * 4
        }

        // People: large → portrait, small → people in a landscape.
        let faceHeight = a.largestFace.map { Double($0.box.height) } ?? 0
        let bodyHeight = a.mainBody?.extent.map { Double($0.height) } ?? 0
        if faceHeight >= 0.09 || bodyHeight >= 0.5 {
            s[.portrait, default: 0] += 2.5 + faceHeight * 4
        } else if faceHeight > 0 || bodyHeight > 0.12 {
            s[.peopleScenery, default: 0] += 2.0
        }

        // Vision's scene labels.
        for (identifier, confidence) in a.labels {
            let id = identifier.lowercased()
            let c = Double(confidence)
            if Self.foodWords.contains(where: { id.contains($0) }) { s[.food, default: 0] += c * 3 }
            if Self.architectureWords.contains(where: { id.contains($0) }) { s[.architecture, default: 0] += c * 2.5 }
            if Self.landscapeWords.contains(where: { id.contains($0) }) { s[.landscape, default: 0] += c * 2.5 }
            if Self.animalWords.contains(where: { id == $0 || id.hasPrefix($0 + "_") }) { s[.pet, default: 0] += c * 1.5 }
        }

        // Pointing down at a table with nobody in the picture suggests food.
        if let pitch = a.pitchDegrees, pitch < -40, faceHeight == 0, bodyHeight == 0 {
            s[.food, default: 0] += 0.6
        }
        // People standing in a big outdoor view.
        if (s[.peopleScenery] ?? 0) > 0 {
            s[.peopleScenery, default: 0] += min(1.5, (s[.landscape] ?? 0) * 0.5 + (s[.architecture] ?? 0) * 0.3)
        }
        return s
    }

    private static let foodWords = [
        "food", "dessert", "baked", "fruit", "vegetable", "beverage", "drink", "coffee", "tea", "meal", "dish",
        "cake", "bread", "pizza", "sushi", "noodle", "pasta", "salad", "soup", "burger", "sandwich", "cookie",
        "pastry", "candy", "chocolate", "wine", "cocktail", "juice", "meat", "seafood", "rice", "egg", "cheese",
        "ice_cream", "tableware", "plate", "bowl", "cup", "utensil", "breakfast", "lunch", "dinner",
    ]
    private static let architectureWords = [
        "structure", "building", "architecture", "skyscraper", "house", "church", "temple", "shrine", "castle",
        "tower", "bridge", "city", "street", "alley", "interior", "room", "office", "hallway", "stairs", "facade",
        "monument", "museum", "station", "store", "shop",
    ]
    private static let landscapeWords = [
        "sky", "cloud", "mountain", "landscape", "beach", "ocean", "sea", "shore", "lake", "river", "waterfall",
        "forest", "tree", "grass", "field", "meadow", "sunset", "sunrise", "snow", "desert", "hill", "valley",
        "canyon", "nature", "garden", "flower", "park", "outdoor",
    ]
    private static let animalWords = ["cat", "dog", "puppy", "kitten", "pet", "animal", "mammal", "canine", "feline"]
}
