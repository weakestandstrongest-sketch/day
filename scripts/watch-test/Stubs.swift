import Foundation
import Observation

// 試験では使わない部分のかわり
@Observable final class Tongue: @unchecked Sendable {
    static let shared = Tongue()
    static let file = "x.gguf"
    static let link = URL(string: "https://example.invalid/x")!
    var stamp = 0
    var ready: Bool { false }
    var progress: Double? { nil }
    func rest(_ after: Double = 60) {}
    func lyrics(_ lines: [String]) async throws -> [String: String] { [:] }
}
final class HibiLLMPlugin {
    static var live: HibiLLMPlugin?
    func fetch(_ url: URL, _ name: String, _ end: @escaping (String?, String?) -> Void) {}
}
enum VoiceNotes { static let busy = false }
