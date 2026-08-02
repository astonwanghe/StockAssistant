import SwiftUI
import Charts
import StockAssistantCore

private enum Theme {
    static let canvas = Color(red: 0.04, green: 0.06, blue: 0.10)
    static let surface = Color(red: 0.08, green: 0.11, blue: 0.17)
    static let surfaceRaised = Color(red: 0.12, green: 0.16, blue: 0.23)
    static let mint = Color(red: 0.23, green: 0.87, blue: 0.66)
    static let red = Color(red: 1.0, green: 0.40, blue: 0.44)
    static let muted = Color(red: 0.55, green: 0.61, blue: 0.70)
}

private struct TrendPoint: Identifiable {
    let id = UUID()
    let day: Int
    let value: Double
}

private let portfolioTrend = [102.0, 100.8, 103.1, 104.4, 103.8, 105.6, 107.2, 106.5, 108.4].enumerated().map { TrendPoint(day: $0.offset, value: $0.element) }

private struct ActionGuidance {
    let headline: String
    let detail: String
    let reviewCondition: String
    let color: Color

    init(for recommendation: Recommendation) {
        switch recommendation {
        case .watch:
            headline = "暂不交易，加入观察"
            detail = "目前证据偏正面，但不足以形成交易指令；不新增仓位，等待下一次数据更新。"
            reviewCondition = "复核条件：趋势持续改善、资讯无重大反向变化且风险指标正常。"
            color = Theme.mint
        case .hold:
            headline = "维持持仓，不加仓"
            detail = "当前没有触发减仓或加仓的充分证据；按既定风险预算继续持有。"
            reviewCondition = "复核条件：趋势转弱、波动显著上升或出现重要资讯时。"
            color = .blue
        case .reviewReduce:
            headline = "优先复核仓位风险"
            detail = "请检查持仓集中度、可承受回撤与最新资讯；由你决定是否调整仓位。"
            reviewCondition = "复核条件：波动回落且证据恢复一致后，再评估是否继续持有。"
            color = .orange
        case .insufficient:
            headline = "暂不采取操作"
            detail = "数据过期或证据不足，系统不输出行动倾向。"
            reviewCondition = "复核条件：获得有效行情与来源可追溯的证据后。"
            color = Theme.muted
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        TabView {
            DashboardView().tabItem { Label("概览", systemImage: "square.grid.2x2.fill") }
            PortfolioView().tabItem { Label("持仓", systemImage: "briefcase.fill") }
            WatchlistView().tabItem { Label("自选", systemImage: "star.fill") }
            SettingsView().tabItem { Label("设置", systemImage: "gearshape.fill") }
        }
        .tint(Theme.mint)
        .preferredColorScheme(.dark)
        .task { if model.snapshots.isEmpty { await model.refresh() } }
        .alert("提示", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("好", role: .cancel) {}
        } message: { Text(model.errorMessage ?? "") }
    }
}

struct DashboardView: View {
    @EnvironmentObject private var model: AppModel
    private var portfolioValue: Double { model.portfolio.positions.reduce(0) { partial, position in partial + Double(position.quantity) * (model.snapshot(for: position.symbol)?.lastPrice ?? position.averageCost) } }
    private var portfolioCost: Double { model.portfolio.positions.reduce(0) { $0 + Double($1.quantity) * $1.averageCost } }
    private var gain: Double { portfolioValue - portfolioCost }
    private var missingQuoteCount: Int { model.portfolio.positions.filter { model.snapshot(for: $0.symbol) == nil }.count }

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.canvas.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 24) {
                        header
                        PortfolioHero(value: portfolioValue, gain: gain, missingQuoteCount: missingQuoteCount)
                        quickReview
                        holdings
                        dataFootnote
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 36)
                }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text("投资总览").font(.system(size: 30, weight: .bold, design: .rounded))
                Text(model.marketStatus).font(.subheadline).foregroundStyle(Theme.muted)
            }
            Spacer()
            Button { Task { await model.refresh() } } label: {
                Image(systemName: model.isLoading ? "arrow.triangle.2.circlepath" : "arrow.clockwise")
                    .font(.headline).foregroundStyle(Theme.mint).frame(width: 42, height: 42)
                    .background(Theme.surfaceRaised, in: Circle())
            }.disabled(model.isLoading)
        }
        .padding(.top, 12)
    }

    private var quickReview: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "需要留意", subtitle: "结合风险与资讯的复核事项")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ReviewCard(icon: "waveform.path.ecg", title: "组合波动", detail: "处于均衡风险范围", tint: Theme.mint)
                    ReviewCard(icon: "newspaper.fill", title: "资讯追踪", detail: "1 条待确认资讯", tint: .orange)
                    ReviewCard(icon: "square.and.pencil", title: "持仓录入", detail: "成本与数量由你本机维护", tint: .blue)
                }
            }
        }
    }

    private var holdings: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { SectionTitle(title: "我的持仓", subtitle: String(model.portfolio.positions.count) + " 个标的"); Spacer(); Text("查看全部").font(.footnote.weight(.semibold)).foregroundStyle(Theme.mint) }
            if model.portfolio.positions.isEmpty {
                Text("请先在“持仓”页录入成本价和当前数量。") .font(.caption).foregroundStyle(Theme.muted)
            }
            ForEach(model.portfolio.positions) { position in
                if let card = model.cards.first(where: { $0.symbol == position.symbol }) {
                    NavigationLink { StockDetailView(card: card) } label: { HoldingCard(card: card, snapshot: model.snapshot(for: card.symbol)) }
                        .buttonStyle(.plain)
                } else {
                    ManualQuotePendingCard(position: position)
                }
            }
        }
    }

    private var dataFootnote: some View {
        Label("演示延迟数据，仅供个人决策复核，不构成交易指令。", systemImage: "info.circle")
            .font(.caption).foregroundStyle(Theme.muted)
    }
}

private struct PortfolioHero: View {
    let value: Double
    let gain: Double
    let missingQuoteCount: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack { Text(missingQuoteCount == 0 ? "总资产估值" : "按成本价估值").font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.72)); Spacer(); Label("本机加密", systemImage: "lock.fill").font(.caption.weight(.semibold)).foregroundStyle(Theme.mint) }
            Text(value, format: .currency(code: "CNY").precision(.fractionLength(0)))
                .font(.system(size: 35, weight: .bold, design: .rounded)).monospacedDigit()
            HStack(spacing: 8) {
                Text(missingQuoteCount == 0 ? "按最新收盘价估算" : "行情待接入") .foregroundStyle(.white.opacity(0.65))
                Text(gain, format: .currency(code: "CNY").precision(.fractionLength(0)))
                    .fontWeight(.bold).foregroundStyle(gain >= 0 ? Theme.mint : Theme.red)
                Spacer()
                Text(missingQuoteCount == 0 ? "收盘价估值" : "成本估值").font(.caption.weight(.bold)).foregroundStyle(Theme.mint).padding(.horizontal, 9).padding(.vertical, 5).background(Theme.mint.opacity(0.14), in: Capsule())
            }.font(.caption)
            Label("组合走势需接入真实行情后显示", systemImage: "chart.xyaxis.line")
                .font(.caption).foregroundStyle(Theme.muted).frame(maxWidth: .infinity, minHeight: 82)
                .background(Theme.surfaceRaised.opacity(0.55), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .padding(20)
        .background(LinearGradient(colors: [Color(red: 0.11, green: 0.25, blue: 0.25), Theme.surface], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(.white.opacity(0.08)))
    }
}

private struct ManualQuotePendingCard: View {
    let position: Position
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "chart.line.uptrend.xyaxis").foregroundStyle(Theme.muted).frame(width: 38, height: 38).background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(position.name).font(.headline).foregroundStyle(.white)
                Text(position.symbol + " · " + String(position.quantity) + " 股 · 成本 ¥" + position.averageCost.formatted(.number.precision(.fractionLength(2))))
                    .font(.caption).foregroundStyle(Theme.muted)
                Text("暂无有效行情，不显示价格或趋势").font(.caption.weight(.semibold)).foregroundStyle(.orange)
            }
            Spacer()
        }
        .padding(16).background(Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

private struct ReviewCard: View {
    let icon: String; let title: String; let detail: String; let tint: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: icon).font(.headline).foregroundStyle(tint).frame(width: 34, height: 34).background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            Spacer()
            Text(title).font(.subheadline.weight(.bold)).foregroundStyle(.white)
            Text(detail).font(.caption).foregroundStyle(Theme.muted).lineLimit(2)
        }
        .frame(width: 160, height: 144, alignment: .leading).padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

private struct HoldingCard: View {
    let card: RecommendationCard; let snapshot: MarketSnapshot?
    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text(card.name).font(.headline).foregroundStyle(.white)
                Text(card.symbol).font(.caption).foregroundStyle(Theme.muted)
                Text(ActionGuidance(for: card.action).headline).font(.caption.weight(.bold)).foregroundStyle(actionColor).lineLimit(1)
            }
            Spacer()
            MiniTrend(change: snapshot?.changePercent ?? 0)
                .frame(width: 76, height: 36)
            VStack(alignment: .trailing, spacing: 5) {
                Text(snapshot?.lastPrice ?? 0, format: .number.precision(.fractionLength(2))).font(.subheadline.weight(.semibold)).foregroundStyle(.white).monospacedDigit()
                Text((snapshot?.changePercent ?? 0).formatted(.number.sign(strategy: .always()).precision(.fractionLength(2))) + "%").font(.caption.weight(.bold)).foregroundStyle((snapshot?.changePercent ?? 0) >= 0 ? Theme.red : Theme.mint)
            }
        }
        .padding(16).background(Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
    private var actionColor: Color { switch card.action { case .watch: Theme.mint; case .hold: .blue; case .reviewReduce: .orange; case .insufficient: Theme.muted } }
}

private struct MiniTrend: View {
    let change: Double
    var body: some View {
        GeometryReader { proxy in
            Path { path in
                let points: [CGFloat] = change >= 0 ? [0.76, 0.66, 0.72, 0.48, 0.55, 0.28] : [0.28, 0.38, 0.30, 0.55, 0.49, 0.74]
                for (index, y) in points.enumerated() {
                    let x = proxy.size.width * CGFloat(index) / CGFloat(points.count - 1)
                    let point = CGPoint(x: x, y: proxy.size.height * y)
                    index == 0 ? path.move(to: point) : path.addLine(to: point)
                }
            }.stroke(change >= 0 ? Theme.red : Theme.mint, style: .init(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
    }
}

private struct SectionTitle: View {
    let title: String; let subtitle: String
    var body: some View { VStack(alignment: .leading, spacing: 3) { Text(title).font(.title3.weight(.bold)).foregroundStyle(.white); Text(subtitle).font(.caption).foregroundStyle(Theme.muted) } }
}

struct StockDetailView: View {
    let card: RecommendationCard
    @EnvironmentObject private var model: AppModel
    var body: some View {
        ZStack {
            Theme.canvas.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let snapshot = model.snapshot(for: card.symbol) {
                        DetailHero(snapshot: snapshot, action: card.action)
                        AICandidatePlanCard(advice: model.aiAdvices[card.symbol])
                    }
                    ActionRecommendationCard(guidance: ActionGuidance(for: card.action))
                    DetailSection(title: "结论与风险") { Text(card.summary).foregroundStyle(.white); ForEach(card.risks, id: \.self) { Label($0, systemImage: "exclamationmark.triangle.fill").font(.subheadline).foregroundStyle(.orange) } }
                    DetailSection(title: "可核验证据") { ForEach(card.evidence) { evidence in EvidenceRow(evidence: evidence) } }
                    if let snapshot = model.snapshot(for: card.symbol) { DetailSection(title: "最新资讯") { ForEach(snapshot.news) { news in VStack(alignment: .leading, spacing: 5) { Text(news.headline).font(.subheadline.weight(.semibold)).foregroundStyle(.white); Text(news.publisher + " · " + news.sentiment).font(.caption).foregroundStyle(Theme.muted) } } } }
                }.padding(20).padding(.bottom, 32)
            }
        }.navigationTitle(card.name)
    }
}

private struct ActionRecommendationCard: View {
    let guidance: ActionGuidance
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Label("建议操作", systemImage: "hand.raised.fill").font(.subheadline.weight(.bold)).foregroundStyle(guidance.color); Spacer(); Text("仅供复核").font(.caption.weight(.bold)).foregroundStyle(Theme.muted) }
            Text(guidance.headline).font(.title3.weight(.bold)).foregroundStyle(.white)
            Text(guidance.detail).font(.subheadline).foregroundStyle(.white.opacity(0.78))
            HStack(alignment: .top, spacing: 8) { Image(systemName: "clock.arrow.circlepath").foregroundStyle(guidance.color); Text(guidance.reviewCondition).font(.caption).foregroundStyle(Theme.muted) }
        }
        .padding(18)
        .background(guidance.color.opacity(0.10), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(guidance.color.opacity(0.25)))
    }
}

private struct AICandidatePlanCard: View {
    let advice: AIAdviceResponse?
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Label("AI 分阶段候选", systemImage: "sparkles").font(.headline).foregroundStyle(Theme.mint)
                Spacer()
                Text(advice == nil ? "尚未生成" : "DeepSeek 返回").font(.caption.weight(.bold)).foregroundStyle(advice == nil ? .orange : Theme.mint)
            }
            if let advice {
                Text(advice.summary).font(.caption).foregroundStyle(.white.opacity(0.82))
                ForEach(advice.stages) { stage in
                    HStack(spacing: 10) {
                        Image(systemName: stage.action == "reduce" ? "arrow.down.circle.fill" : "arrow.up.circle.fill").foregroundStyle(stage.action == "reduce" ? .orange : Theme.mint)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(stageTitle(stage))
                                .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            Text(stage.rationale).font(.caption).foregroundStyle(Theme.muted)
                        }
                    }
                }
                Text("置信度：" + advice.confidence + " · 仅供复核，不会自动下单。") .font(.caption2).foregroundStyle(Theme.muted)
            } else {
                Text("仅在真实行情、可核验证据与 DeepSeek 服务均可用时生成候选计划。当前不会用占位价格或固定数量代替真实建议。")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
        }
        .padding(18)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.mint.opacity(0.25)))
    }

    private func stageTitle(_ stage: AIAdviceStage) -> String {
        let condition = stage.trigger == "above" ? "上涨至 ¥" : "下跌至 ¥"
        let action = stage.action == "reduce" ? "候选减仓 " : "候选加仓 "
        let price = stage.targetPrice.formatted(.number.precision(.fractionLength(2)))
        return condition + price + "：" + action + String(stage.quantity) + " 股"
    }
}

private struct DetailHero: View {
    let snapshot: MarketSnapshot; let action: Recommendation
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack { Text(snapshot.symbol).font(.caption).foregroundStyle(Theme.muted); Spacer(); Text(action.rawValue).font(.caption.weight(.bold)).foregroundStyle(Theme.mint).padding(.horizontal, 9).padding(.vertical, 5).background(Theme.mint.opacity(0.15), in: Capsule()) }
            Text(snapshot.lastPrice, format: .number.precision(.fractionLength(2))).font(.system(size: 38, weight: .bold, design: .rounded)).foregroundStyle(.white).monospacedDigit()
            Text(snapshot.changePercent.formatted(.number.sign(strategy: .always()).precision(.fractionLength(2))) + "% 今日").font(.headline).foregroundStyle(snapshot.changePercent >= 0 ? Theme.red : Theme.mint)
            Label("当前为演示行情，不展示真实趋势图", systemImage: "exclamationmark.triangle.fill")
                .font(.caption).foregroundStyle(.orange).frame(maxWidth: .infinity, minHeight: 76)
                .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            Text(snapshot.source + " · " + snapshot.freshness.rawValue + " · " + snapshot.asOf.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(Theme.muted)
        }.padding(20).background(Theme.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

private struct DetailSection<Content: View>: View {
    let title: String; @ViewBuilder let content: Content
    var body: some View { VStack(alignment: .leading, spacing: 14) { Text(title).font(.headline).foregroundStyle(.white); content }.padding(18).background(Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous)) }
}

private struct EvidenceRow: View {
    let evidence: Evidence
    var body: some View { HStack(alignment: .top, spacing: 12) { Image(systemName: "checkmark.seal.fill").foregroundStyle(Theme.mint); VStack(alignment: .leading, spacing: 4) { Text(evidence.kind.rawValue + " · " + evidence.title).font(.subheadline.weight(.semibold)).foregroundStyle(.white); Text(evidence.detail).font(.caption).foregroundStyle(.white.opacity(0.72)); Text(evidence.source + " · " + evidence.capturedAt.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(Theme.muted) } } }
}

struct PortfolioView: View {
    @EnvironmentObject private var model: AppModel
    @State private var editingPosition: Position?
    @State private var isPresentingEditor = false

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.canvas.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        SectionTitle(title: "手动持仓", subtitle: "本机加密保存 · 可随时更新")
                        DetailSection(title: "录入方式") {
                            Label("不连接券商账户", systemImage: "lock.shield.fill").foregroundStyle(.white)
                            Text("请自行录入每只股票的成本价和当前持仓数量。发生实际买卖后，在此更新即可。")
                                .font(.caption).foregroundStyle(Theme.muted)
                            Button { editingPosition = nil; isPresentingEditor = true } label: {
                                Label("录入一只股票", systemImage: "plus.circle.fill")
                            }
                            .buttonStyle(.borderedProminent).tint(Theme.mint).foregroundStyle(Theme.canvas)
                        }

                        if model.portfolio.positions.isEmpty {
                            DetailSection(title: "当前持仓") {
                                Text("尚未录入持仓").font(.headline).foregroundStyle(.white)
                                Text("录入后将显示估值、风险复核和 AI 候选计划。")
                                    .font(.caption).foregroundStyle(Theme.muted)
                            }
                        } else {
                            DetailSection(title: "当前持仓") {
                                ForEach(model.portfolio.positions) { position in
                                    HStack(spacing: 12) {
                                        Button { editingPosition = position; isPresentingEditor = true } label: {
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(position.name).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                                Text(position.symbol + " · 成本 ¥" + position.averageCost.formatted(.number.precision(.fractionLength(2))))
                                                    .font(.caption).foregroundStyle(Theme.muted)
                                            }
                                            Spacer()
                                            Text(String(position.quantity) + " 股").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.mint)
                                        }
                                        .buttonStyle(.plain)
                                        Button(role: .destructive) { model.removeManualPosition(symbol: position.symbol) } label: {
                                            Image(systemName: "trash").font(.caption)
                                        }
                                        .buttonStyle(.borderless)
                                    }
                                    if position.id != model.portfolio.positions.last?.id { Divider() }
                                }
                            }
                        }
                    }
                    .padding(20)
                }
            }
            .navigationTitle("持仓")
            .sheet(isPresented: $isPresentingEditor) {
                ManualPositionEditor(position: editingPosition) { symbol, name, quantity, averageCost in
                    model.saveManualPosition(symbol: symbol, name: name, quantity: quantity, averageCost: averageCost)
                }
            }
        }
    }
}

private struct ManualPositionEditor: View {
    @Environment(\.dismiss) private var dismiss
    let position: Position?
    let onSave: (String, String, Int, Double) -> Void
    @State private var symbol: String
    @State private var name: String
    @State private var quantity: String
    @State private var averageCost: String
    @State private var validationMessage: String?

    init(position: Position?, onSave: @escaping (String, String, Int, Double) -> Void) {
        self.position = position
        self.onSave = onSave
        _symbol = State(initialValue: position?.symbol ?? "")
        _name = State(initialValue: position?.name ?? "")
        _quantity = State(initialValue: position.map { String($0.quantity) } ?? "")
        _averageCost = State(initialValue: position.map { $0.averageCost.formatted(.number.precision(.fractionLength(2))) } ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("股票") {
                    TextField("证券代码，例如 600036.SH", text: $symbol)
                    TextField("股票名称，例如 招商银行", text: $name)
                }
                Section("当前持仓") {
                    TextField("持仓数量（股）", text: $quantity)
                    TextField("持仓成本价（元/股）", text: $averageCost)
                }
                Section {
                    Text("此记录仅保存在本机加密存储中。保存的是你手动确认的当前成本与数量，不会连接或读取券商账户。")
                        .font(.caption).foregroundStyle(Theme.muted)
                    if let validationMessage { Text(validationMessage).font(.caption).foregroundStyle(.red) }
                }
            }
            .navigationTitle(position == nil ? "录入持仓" : "更新持仓")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }.fontWeight(.semibold)
                }
            }
        }
    }

    private func save() {
        let normalizedQuantity = Int(quantity.trimmingCharacters(in: .whitespacesAndNewlines))
        let normalizedCost = Double(averageCost.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespacesAndNewlines))
        guard let normalizedQuantity, let normalizedCost, normalizedQuantity > 0, normalizedCost > 0,
              !symbol.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            validationMessage = "请填写有效的代码、名称、正整数数量与正数成本价。"
            return
        }
        onSave(symbol, name, normalizedQuantity, normalizedCost)
        dismiss()
    }
}

struct WatchlistView: View {
    @EnvironmentObject private var model: AppModel
    @State private var symbol = ""
    var body: some View { NavigationStack { ZStack { Theme.canvas.ignoresSafeArea(); VStack(spacing: 16) { HStack { TextField("例如 000001.SZ", text: $symbol).textFieldStyle(.plain).padding(14).background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 14)); Button("加入") { model.addWatchlist(symbol: symbol); symbol = "" }.buttonStyle(.borderedProminent).tint(Theme.mint).foregroundStyle(Theme.canvas) }.padding(.horizontal, 20); List { if model.portfolio.watchlist.isEmpty { Text("尚未添加自选股").foregroundStyle(Theme.muted).listRowBackground(Theme.canvas) } else { ForEach(model.portfolio.watchlist, id: \.self) { item in Text(item).foregroundStyle(.white).listRowBackground(Theme.surface) }.onDelete { model.portfolio.watchlist.remove(atOffsets: $0) } } }.scrollContentBackground(.hidden) } }.navigationTitle("自选股") } }
}

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showPrivacy = false
    var body: some View { NavigationStack { ZStack { Theme.canvas.ignoresSafeArea(); ScrollView { VStack(alignment: .leading, spacing: 18) { SectionTitle(title: "设置", subtitle: "风险、提醒与数据边界"); DetailSection(title: "AI 分析服务") { HStack { Label("服务状态", systemImage: model.aiServiceURL.isEmpty ? "circle.dashed" : "circle.fill").foregroundStyle(model.aiServiceURL.isEmpty ? Theme.muted : Theme.mint); Spacer(); Text(model.aiServiceURL.isEmpty ? "未连接" : "待验证").font(.caption.weight(.bold)).foregroundStyle(model.aiServiceURL.isEmpty ? Theme.muted : .orange) }; TextField("后端地址，例如 https://api.example.com", text: $model.aiServiceURL).padding(12).background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 12)); Toggle("启用 AI 候选分析", isOn: $model.aiAnalysisEnabled).tint(Theme.mint).foregroundStyle(.white); Label("DeepSeek API Key 仅在服务端配置", systemImage: "lock.shield.fill").font(.caption).foregroundStyle(Theme.muted); Text("启用后，App 仅向你的后端发送必要的行情与手动持仓摘要，由后端调用 DeepSeek 生成候选建议。") .font(.caption).foregroundStyle(Theme.muted) }; DetailSection(title: "风险与提醒") { HStack { Text("风险偏好").foregroundStyle(.white); Spacer(); Text("均衡").foregroundStyle(Theme.mint) }; Divider(); Stepper("日内变动阈值：" + model.notificationThreshold.formatted(.number.precision(.fractionLength(1))) + "%", value: $model.notificationThreshold, in: 1...15, step: 0.5).foregroundStyle(.white); Button("允许价格/风险提醒") { Task { await model.requestNotifications() } }.buttonStyle(.bordered).tint(Theme.mint) }; DetailSection(title: "数据与隐私") { HStack { Text("存储方式").foregroundStyle(.white); Spacer(); Text("本机加密优先").foregroundStyle(Theme.muted) }; HStack { Text("行情提供方").foregroundStyle(.white); Spacer(); Text("Tushare 网关（待配置）").foregroundStyle(Theme.muted) }; Button("查看数据授权说明") { showPrivacy = true }.foregroundStyle(Theme.mint) }; DetailSection(title: "使用边界") { Text("仅供个人使用；不构成证券投资咨询、投资建议或收益承诺。请独立判断并承担投资风险。") .font(.caption).foregroundStyle(Theme.muted); Text("本 App 不提供自动交易功能。") .font(.caption).foregroundStyle(Theme.muted) } }.padding(20) } }.navigationTitle("设置").sheet(isPresented: $showPrivacy) { PrivacySheet() } } }
}

private struct PrivacySheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View { NavigationStack { ZStack { Theme.canvas.ignoresSafeArea(); ScrollView { Text("持仓、偏好与提醒规则设计为加密保存在设备本机。持仓由你手动录入和更新，App 不连接券商账户、不收集交易密码。行情通过受控网关获取，网关不应持久化持仓。") .foregroundStyle(.white).padding(20) } }.navigationTitle("数据授权说明").toolbar { ToolbarItem { Button("完成") { dismiss() }.foregroundStyle(Theme.mint) } } } }
}
