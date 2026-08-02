import Foundation
import SwiftUI
import StockAssistantCore
#if os(iOS)
import UserNotifications
#endif

@MainActor
final class AppModel: ObservableObject {
    @Published var snapshots: [MarketSnapshot] = []
    @Published var cards: [RecommendationCard] = []
    @Published var portfolio = Portfolio()
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var notificationThreshold = 5.0
    @Published var aiServiceURL = ""
    @Published var aiAnalysisEnabled = false
    @Published var aiAdvices: [String: AIAdviceResponse] = [:]

    private let engine = RecommendationEngine()
    private let portfolioStore: LocalPortfolioStore?

    init() {
        let store = try? LocalPortfolioStore()
        portfolioStore = store
        Task { [weak self, store] in
            guard let self, let store else { return }
            do {
                let saved = try await store.load()
                if !saved.positions.isEmpty || !saved.watchlist.isEmpty {
                    self.portfolio = saved
                    await self.refresh()
                }
            } catch {
                self.errorMessage = "无法读取本机持仓，请重新录入。"
            }
        }
    }

    var marketStatus: String {
        aiServiceURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "未配置真实行情服务" : "Tushare 交易日收盘行情"
    }

    private var market: any MarketDataProvider {
        guard let url = URL(string: aiServiceURL.trimmingCharacters(in: .whitespacesAndNewlines)), url.scheme != nil else { return UnconfiguredMarketProvider() }
        return TushareGatewayProvider(gatewayURL: url)
    }

    func refresh() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let symbols = portfolio.positions.map(\.symbol) + portfolio.watchlist
            let names = Dictionary(uniqueKeysWithValues: portfolio.positions.map { ($0.symbol, $0.name) })
            snapshots = try await market.snapshots(for: Array(Set(symbols))).map { snapshot in
                guard let name = names[snapshot.symbol] else { return snapshot }
                return MarketSnapshot(symbol: snapshot.symbol, name: name, lastPrice: snapshot.lastPrice, changePercent: snapshot.changePercent, trendScore: snapshot.trendScore, volatilityPercent: snapshot.volatilityPercent, freshness: snapshot.freshness, source: snapshot.source, asOf: snapshot.asOf, evidence: snapshot.evidence, news: snapshot.news)
            }
            cards = snapshots.map(engine.evaluate).sorted { rank($0.action) < rank($1.action) }
            if aiAnalysisEnabled { await refreshAIAdvice() }
            await scheduleRiskNotifications()
        } catch { errorMessage = error.localizedDescription }
    }

    func snapshot(for symbol: String) -> MarketSnapshot? { snapshots.first { $0.symbol == symbol } }
    func addWatchlist(symbol: String) {
        let normalized = symbol.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty, !portfolio.watchlist.contains(normalized), !portfolio.positions.contains(where: { $0.symbol == normalized }) else { return }
        portfolio.watchlist.append(normalized)
        savePortfolio()
    }

    func saveManualPosition(symbol: String, name: String, quantity: Int, averageCost: Double) {
        let normalizedSymbol = symbol.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedSymbol.isEmpty, !normalizedName.isEmpty, quantity > 0, averageCost > 0 else {
            errorMessage = "请填写有效的证券代码、名称、持仓数量和成本价。"
            return
        }
        let position = Position(symbol: normalizedSymbol, name: normalizedName, quantity: quantity, averageCost: averageCost)
        if let index = portfolio.positions.firstIndex(where: { $0.symbol == normalizedSymbol }) {
            portfolio.positions[index] = position
        } else {
            portfolio.positions.append(position)
        }
        savePortfolio()
        Task { await refresh() }
    }

    func removeManualPosition(symbol: String) {
        portfolio.positions.removeAll { $0.symbol == symbol }
        snapshots.removeAll { $0.symbol == symbol }
        cards.removeAll { $0.symbol == symbol }
        savePortfolio()
    }

    func requestNotifications() async {
#if os(iOS)
        do { try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) }
        catch { errorMessage = error.localizedDescription }
#else
        errorMessage = "本地提醒会在 iPhone App 中可用。"
#endif
    }

    private func scheduleRiskNotifications() async {
#if os(iOS)
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized else { return }
        for card in cards {
            guard let snapshot = snapshot(for: card.symbol), card.action == .reviewReduce || abs(snapshot.changePercent) >= notificationThreshold else { continue }
            let content = UNMutableNotificationContent()
            content.title = card.name + "：需要复核"
            content.body = "触发风险/价格条件；数据时间 " + snapshot.asOf.formatted(date: .omitted, time: .shortened) + "。不构成交易指令。"
            content.sound = .default
            let request = UNNotificationRequest(identifier: "risk-review-" + card.symbol, content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false))
            try? await center.add(request)
        }
#endif
    }

    private func rank(_ action: Recommendation) -> Int {
        switch action { case .reviewReduce: 0; case .insufficient: 1; case .watch: 2; case .hold: 3 }
    }

    private func savePortfolio() {
        let portfolio = portfolio
        guard let portfolioStore else { return }
        Task { try? await portfolioStore.save(portfolio) }
    }

    private func refreshAIAdvice() async {
        guard let baseURL = URL(string: aiServiceURL.trimmingCharacters(in: .whitespacesAndNewlines)), baseURL.scheme != nil else { return }
        for snapshot in snapshots where snapshot.freshness != .stale {
            let freshness = snapshot.freshness == .current ? "current" : "delayed"
            let payload = AdviceRequestPayload(symbol: snapshot.symbol, market: .init(lastPrice: snapshot.lastPrice, freshness: freshness, evidence: snapshot.evidence, news: snapshot.news), position: portfolio.positions.first(where: { $0.symbol == snapshot.symbol }))
            var request = URLRequest(url: baseURL.appending(path: "v1/advice"))
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONEncoder().encode(payload)
            guard let (data, response) = try? await URLSession.shared.data(for: request), let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode), let advice = try? JSONDecoder.stockAssistant.decode(AIAdviceResponse.self, from: data) else { continue }
            aiAdvices[snapshot.symbol] = advice
        }
    }
}

private struct AdviceRequestPayload: Encodable {
    struct Market: Encodable {
        let lastPrice: Double
        let freshness: String
        let evidence: [Evidence]
        let news: [NewsItem]
    }
    let symbol: String
    let market: Market
    let position: Position?
}

struct AIAdviceResponse: Decodable {
    let summary: String
    let confidence: String
    let stages: [AIAdviceStage]
    let evidence: [String]
    let risks: [String]
    let dataLimitations: [String]

    enum CodingKeys: String, CodingKey {
        case summary, confidence, stages, evidence, risks
        case dataLimitations = "data_limitations"
    }
}

struct AIAdviceStage: Decodable, Identifiable {
    let trigger: String
    let targetPrice: Double
    let action: String
    let quantity: Int
    let rationale: String
    var id: String { trigger + "-" + action + "-" + String(targetPrice) }

    enum CodingKeys: String, CodingKey {
        case trigger, action, quantity, rationale
        case targetPrice = "target_price"
    }
}
