import Foundation
import FoundationModels
import BestShotCore

@Generable
struct PhotoReason {
    @Guide(description: "One friendly, factual sentence under 25 words explaining why this photo is best. Mention photo numbers when useful. Do not invent details.")
    let text: String
}

/// On-device Apple Intelligence reason generator with a 3 s timeout and template fallback (§7.6).
struct FoundationModelReasoner: Reasoner {
    static let instructions = """
        You explain why a photo was chosen as the best of a group of similar photos.
        Use ONLY the provided facts. Be concise and warm. No emojis.
        """

    var timeout: Duration = .seconds(3)

    static var isAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability { return true }
        return false
    }

    static var availabilityDescription: String {
        switch SystemLanguageModel.default.availability {
        case .available: "Available"
        case .unavailable(.deviceNotEligible): "Device not eligible"
        case .unavailable(.appleIntelligenceNotEnabled): "Apple Intelligence is off"
        case .unavailable(.modelNotReady): "Model not ready (downloading?)"
        case .unavailable: "Unavailable"
        }
    }

    func prewarm() {
        guard Self.isAvailable else { return }
        LanguageModelSession(instructions: Self.instructions).prewarm()
    }

    func reason(facts: [ReasonFact], bestIndex: Int, photoCount: Int, scene: SceneType) async -> String {
        let fallback = TemplateReasoner.reason(facts: facts, photoCount: photoCount, scene: scene)
        guard Self.isAvailable else { return fallback }
        let factLines = TemplateReasoner.describeFacts(facts.filter { !$0.isCloseCall }, best: bestIndex,
                                                       photoCount: photoCount)
        let prompt = """
            Scene: \(scene.displayName.lowercased()) photo, \(photoCount) shots. Best: photo \(bestIndex).
            Facts:
            \(factLines)
            """
        let timeout = self.timeout
        let generated: String? = await withTaskGroup(of: String?.self) { group in
            group.addTask {
                do {
                    // A fresh session per batch keeps the context small.
                    let session = LanguageModelSession(instructions: Self.instructions)
                    let response = try await session.respond(to: prompt, generating: PhotoReason.self)
                    return response.content.text
                } catch {
                    print("FoundationModels failed: \(error)")
                    return nil
                }
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        guard let text = generated?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return fallback
        }
        return text
    }
}
