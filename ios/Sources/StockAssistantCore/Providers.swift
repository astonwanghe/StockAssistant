import Foundation

public protocol MarketDataProvider: Sendable {
    func snapshots(for symbols: [String]) async throws -> [MarketSnapshot]
}

public enum ProviderError: LocalizedError {
    case marketGatewayNotConfigured
    case invalidGatewayResponse
    public var errorDescription: String? {
        switch self {
        case .marketGatewayNotConfigured: return "请先在设置中填写真实行情服务地址"
        case .invalidGatewayResponse: return "行情网关响应无效"
        }
    }
}

/// Calls a private gateway, never Tushare directly. The gateway owns the Tushare token and data-use checks.
public struct TushareGatewayProvider: MarketDataProvider {
    public let gatewayURL: URL
    public init(gatewayURL: URL) { self.gatewayURL = gatewayURL }
    public func snapshots(for symbols: [String]) async throws -> [MarketSnapshot] {
        var components = URLComponents(url: gatewayURL.appending(path: "v1/market/snapshot"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "symbols", value: symbols.joined(separator: ","))]
        let (data, response) = try await URLSession.shared.data(from: components.url!)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw ProviderError.invalidGatewayResponse }
        return try JSONDecoder.stockAssistant.decode([MarketSnapshot].self, from: data)
    }
}

public struct UnconfiguredMarketProvider: MarketDataProvider {
    public init() {}
    public func snapshots(for symbols: [String]) async throws -> [MarketSnapshot] {
        throw ProviderError.marketGatewayNotConfigured
    }
}

public extension JSONDecoder {
    static let stockAssistant: JSONDecoder = {
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601; return decoder
    }()
}
