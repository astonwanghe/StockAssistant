import Foundation

/// A safe boundary for any future LLM integration. The app supplies only verified evidence and validates the result.
public protocol RecommendationNarrator: Sendable {
    func narrate(card: RecommendationCard) async throws -> String
}

public struct EvidenceBoundNarrator: RecommendationNarrator {
    public init() {}
    public func narrate(card: RecommendationCard) async throws -> String {
        let sources = Set(card.evidence.map(\.source)).joined(separator: "、")
        return card.summary + " 依据：" + (sources.isEmpty ? "无" : sources) + "。风险：" + card.risks.joined(separator: "；")
    }
}
