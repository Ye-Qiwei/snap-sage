import Foundation

/// The six shooting scenes the app knows. Each has its own rule-card file (`<rawValue>.json`).
enum SceneKind: String, CaseIterable, Identifiable, Codable {
    case portrait
    case peopleScenery = "people_scenery"
    case landscape
    case architecture
    case food
    case pet

    var id: String { rawValue }

    var nameKey: L10nKey {
        switch self {
        case .portrait: return .scenePortrait
        case .peopleScenery: return .scenePeopleScenery
        case .landscape: return .sceneLandscape
        case .architecture: return .sceneArchitecture
        case .food: return .sceneFood
        case .pet: return .scenePet
        }
    }

    var symbolName: String {
        switch self {
        case .portrait: return "person.crop.square"
        case .peopleScenery: return "figure.hiking"
        case .landscape: return "mountain.2"
        case .architecture: return "building.columns"
        case .food: return "fork.knife"
        case .pet: return "pawprint"
        }
    }
}
