import Foundation
import StockAssistantCore

func fixture(freshness: DataFreshness, trend: Int, change: Double, volatility: Double) -> MarketSnapshot {
    MarketSnapshot(symbol: "600000.SH", name: "测试股份", lastPrice: 10, changePercent: change, trendScore: trend, volatilityPercent: volatility, freshness: freshness, source: "测试源", asOf: Date(), evidence: [Evidence(kind: .technical, title: "趋势", detail: "测试", source: "测试源", capturedAt: Date())], news: [])
}

let engine = RecommendationEngine()
let stale = engine.evaluate(snapshot: fixture(freshness: .stale, trend: 90, change: 4, volatility: 10))
precondition(stale.action == .insufficient && !stale.isActionable, "过期数据必须降级")

let volatile = engine.evaluate(snapshot: fixture(freshness: .delayed, trend: 70, change: 1, volatility: 40))
precondition(volatile.action == .reviewReduce, "高波动必须请求复核")

let positive = engine.evaluate(snapshot: fixture(freshness: .delayed, trend: 70, change: 1, volatility: 20))
precondition(positive.action == .watch && positive.summary.contains("复核"), "正向趋势只能产生可复核的关注信号")

print("StockAssistantChecks passed: 3 recommendation safety checks")
