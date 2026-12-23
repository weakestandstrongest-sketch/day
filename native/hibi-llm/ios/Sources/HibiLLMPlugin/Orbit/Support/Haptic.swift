import UIKit

/// 指に返る軽い振動（設定でオフにできる）
@MainActor
enum Haptic {
    static let key = "ui.haptics"
    private static var on: Bool { OrbitEmbed.defaults.object(forKey: key) as? Bool ?? true }

    static func tap() { if on { UIImpactFeedbackGenerator(style: .light).impactOccurred() } }
    static func firm() { if on { UIImpactFeedbackGenerator(style: .medium).impactOccurred() } }
    static func tick() { if on { UISelectionFeedbackGenerator().selectionChanged() } }
}
