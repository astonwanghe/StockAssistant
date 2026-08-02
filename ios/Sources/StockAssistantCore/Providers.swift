import Foundation

public protocol BrokerPortfolioProvider: Sendable {
    func authorizationState() async -> BrokerAuthorizationState
    func fetchPortfolio() async throws -> Portfolio
}

public enum BrokerAuthorizationState: Equatable, Sendable {
    case unavailable(reason: String)
    case authorizedReadOnly
}

/// Deliberately not a web-login implementation. Enable only after CITIC provides a documented official read-only flow.
public struct CITICReadOnlyProvider: BrokerPortfolioProvider {
    public init() {}
    public func authorizationState() async -> BrokerAuthorizationState {
        .unavailable(reason: "等待中信证券提供面向个人第三方应用的官方只读授权接口。")
    }
    public func fetchPortfolio() async throws -> Portfolio { throw ProviderError.brokerAuthorizationUnavailable }
}

public protocol MarketDataProvider: Sendable {
    func snapshots(for symbols: [String]) async throws -> [MarketSnapshot]
}

public enum ProviderError: LocalizedError {
    case brokerAuthorizationUnavailable
    case invalidGatewayResponse
    public var errorDescription: String? {
        switch self {
        case .brokerAuthorizationUnavailable: return "券商只读授权尚不可用"
        case .invalidGatewayResponse: return "行情网关响应无效"
        }
    }
}

/// Calls a private gateway, never Tushare directly. The gateway owns the Tushare token and data-use checks.
public struct TushareGatewayProvider: MarketDataProvider {
    public let gatewayURL: URL
    public init(gatewayURL: URL) { self.gatewayURL = gatewayURL }
    public func snapshots(for symbols: [String]) async throws -> [MarketSnapshot] {
        var components = URLComponents(url: gatewayURL.appending(path: "/v1/market/snapshot"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "symbols", value: symbols.joined(separator: ","))]
        let (data, response) = try await URLSession.shared.data(from: components.url!)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw ProviderError.invalidGatewayResponse }
        return try JSONDecoder.stockAssistant.decode([MarketSnapshot].self, from: data)
    }
}

public struct DemoMarketProvider: MarketDataProvider {
    public init() {}
    public func snapshots(for symbols: [String]) async throws -> [MarketSnapshot] {
        let now = Date()
        return symbols.map { symbol in
            let isBank = symbol == "600036.SH"
            return MarketSnapshot(symbol: symbol, name: isBank ? "招商银行" : "贵州茅台", lastPrice: isBank ? 42.18 : 1_428.50, changePercent: isBank ? 0.82 : -1.34, trendScore: isBank ? 62 : 44, volatilityPercent: isBank ? 18 : 31, freshness: .delayed, source: "演示数据（非交易用途）", asOf: now.addingTimeInterval(-900), evidence: [
                Evidence(kind: .technical, title: "20 日趋势", detail: isBank ? "价格位于 20 日均线附近" : "短期趋势转弱", source: "演示数据", capturedAt: now),
                Evidence(kind: .market, title: "市场环境", detail: "市场波动上升，需控制仓位集中度", source: "演示数据", capturedAt: now)
            ], news: [NewsItem(headline: isBank ? "持仓相关资讯待接入授权新闻源" : "持仓相关资讯待接入授权新闻源", publisher: "演示数据", publishedAt: now.addingTimeInterval(-3_600), sentiment: "中性")])
        }
    }
}

public extension JSONDecoder {
    static let stockAssistant: JSONDecoder = {
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601; return decoder
    }()
}
