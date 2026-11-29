import Foundation
import BestShotCore

/// Turns ranking facts into a short, human sentence (§7.6).
protocol Reasoner: Sendable {
    func reason(facts: [ReasonFact], bestIndex: Int, photoCount: Int, scene: SceneType) async -> String
    func prewarm()
}

struct TemplateReasonerAdapter: Reasoner {
    func reason(facts: [ReasonFact], bestIndex: Int, photoCount: Int, scene: SceneType) async -> String {
        TemplateReasoner.reason(facts: facts, photoCount: photoCount, scene: scene)
    }

    func prewarm() {}
}
