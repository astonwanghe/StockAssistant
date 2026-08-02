import Foundation

public enum Recommendation: String, Codable, CaseIterable, Sendable {
    case watch = "关注"
    case hold = "持有"
    case reviewReduce = "复核减仓"
    case insufficient = "暂不建议"
}

public enum DataFreshness: String, Codable, Sendable {
    case delayed = "延迟数据"
    case current = "实时数据"
    case stale = "数据过期"
}

public enum EvidenceKind: String, Codable, Sendable {
    case technical = "趋势"
    case fundamentals = "基本面"
    case market = "市场"
    case news = "资讯"
}

public struct Evidence: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let kind: EvidenceKind
    public let title: String
    public let detail: String
    public let source: String
    public let capturedAt: Date

    public init(id: UUID = UUID(), kind: EvidenceKind, title: String, detail: String, source: String, capturedAt: Date) {
        self.id = id; self.kind = kind; self.title = title; self.detail = detail; self.source = source; self.capturedAt = capturedAt
    }
}

public struct NewsItem: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let headline: String
    public let publisher: String
    public let publishedAt: Date
    public let url: URL?
    public let sentiment: String

    public init(id: UUID = UUID(), headline: String, publisher: String, publishedAt: Date, url: URL? = nil, sentiment: String) {
        self.id = id; self.headline = headline; self.publisher = publisher; self.publishedAt = publishedAt; self.url = url; self.sentiment = sentiment
    }
}

public struct MarketSnapshot: Identifiable, Codable, Hashable, Sendable {
    public let symbol: String
    public let name: String
    public let lastPrice: Double
    public let changePercent: Double
    public let trendScore: Int
    public let volatilityPercent: Double
    public let freshness: DataFreshness
    public let source: String
    public let asOf: Date
    public let evidence: [Evidence]
    public let news: [NewsItem]

    public var id: String { symbol }
    public init(symbol: String, name: String, lastPrice: Double, changePercent: Double, trendScore: Int, volatilityPercent: Double, freshness: DataFreshness, source: String, asOf: Date, evidence: [Evidence], news: [NewsItem]) {
        self.symbol = symbol; self.name = name; self.lastPrice = lastPrice; self.changePercent = changePercent; self.trendScore = trendScore; self.volatilityPercent = volatilityPercent; self.freshness = freshness; self.source = source; self.asOf = asOf; self.evidence = evidence; self.news = news
    }
}

public struct Position: Identifiable, Codable, Hashable, Sendable {
    public let symbol: String
    public var name: String
    public var quantity: Int
    public var averageCost: Double
    public var id: String { symbol }
    public init(symbol: String, name: String, quantity: Int, averageCost: Double) { self.symbol = symbol; self.name = name; self.quantity = quantity; self.averageCost = averageCost }
}

public struct RecommendationCard: Identifiable, Codable, Sendable {
    public let id: String
    public let symbol: String
    public let name: String
    public let action: Recommendation
    public let summary: String
    public let evidence: [Evidence]
    public let risks: [String]
    public let generatedAt: Date
    public let isActionable: Bool
}

public struct Portfolio: Codable, Sendable {
    public var positions: [Position]
    public var watchlist: [String]
    public init(positions: [Position] = [], watchlist: [String] = []) { self.positions = positions; self.watchlist = watchlist }
}
