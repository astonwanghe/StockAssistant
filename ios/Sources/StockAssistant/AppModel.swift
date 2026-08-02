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
    @Published var portfolio = Portfolio(positions: [
        Position(symbol: "600036.SH", name: "招商银行", quantity: 500, averageCost: 39.60),
        Position(symbol: "600519.SH", name: "贵州茅台", quantity: 10, averageCost: 1_460)
    ], watchlist: [])
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var useDemoData = true
    @Published var notificationThreshold = 5.0
    @Published var aiServiceURL = ""
    @Published var aiAnalysisEnabled = false

    private let market: any MarketDataProvider = DemoMarketProvider()
    private let engine = RecommendationEngine()

    func refresh() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let symbols = portfolio.positions.map(\.symbol) + portfolio.watchlist
            snapshots = try await market.snapshots(for: Array(Set(symbols)))
            cards = snapshots.map(engine.evaluate).sorted { rank($0.action) < rank($1.action) }
            await scheduleRiskNotifications()
        } catch { errorMessage = error.localizedDescription }
    }

    func snapshot(for symbol: String) -> MarketSnapshot? { snapshots.first { $0.symbol == symbol } }
    func addWatchlist(symbol: String) {
        let normalized = symbol.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty, !portfolio.watchlist.contains(normalized), !portfolio.positions.contains(where: { $0.symbol == normalized }) else { return }
        portfolio.watchlist.append(normalized)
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
}
