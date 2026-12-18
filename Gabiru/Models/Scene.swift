import Foundation

struct StudioScene: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var layers: [Layer] = []
}
