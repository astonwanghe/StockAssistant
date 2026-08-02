import Foundation

public struct RecommendationEngine: Sendable {
    public init() {}
    public func evaluate(snapshot: MarketSnapshot) -> RecommendationCard {
        let stale = snapshot.freshness == .stale
        let missingEvidence = snapshot.evidence.isEmpty
        let highVolatility = snapshot.volatilityPercent >= 35
        let action: Recommendation
        let risks: [String]
        if stale || missingEvidence {
            action = .insufficient
            risks = [stale ? "行情数据已过期" : "缺少可核验的结构化证据"]
        } else if highVolatility || (snapshot.trendScore < 40 && snapshot.changePercent < -3) {
            action = .reviewReduce
            risks = [highVolatility ? "波动率较高，请复核风险承受能力" : "趋势与价格表现同时转弱"]
        } else if snapshot.trendScore >= 60 && snapshot.changePercent >= 0 {
            action = .watch
            risks = ["仍需关注市场整体波动与资讯变化"]
        } else {
            action = .hold
            risks = ["信号未构成交易指令"]
        }
        let summary = "基于 " + snapshot.source + " 的 " + snapshot.freshness.rawValue + "：" + action.rawValue + "。请结合个人目标与风险承受能力复核。"
        return RecommendationCard(id: snapshot.symbol, symbol: snapshot.symbol, name: snapshot.name, action: action, summary: summary, evidence: snapshot.evidence, risks: risks, generatedAt: Date(), isActionable: action != .insufficient)
    }
}
