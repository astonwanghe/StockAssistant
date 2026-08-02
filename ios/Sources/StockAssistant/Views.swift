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

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.canvas.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 24) {
                        header
                        PortfolioHero(value: portfolioValue, gain: gain)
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
                Text("A 股 · 数据延迟 15 分钟").font(.subheadline).foregroundStyle(Theme.muted)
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
                    ReviewCard(icon: "lock.shield.fill", title: "券商连接", detail: "等待官方只读授权", tint: .blue)
                }
            }
        }
    }

    private var holdings: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { SectionTitle(title: "我的持仓", subtitle: String(model.cards.count) + " 个标的"); Spacer(); Text("查看全部").font(.footnote.weight(.semibold)).foregroundStyle(Theme.mint) }
            ForEach(model.cards) { card in
                NavigationLink { StockDetailView(card: card) } label: { HoldingCard(card: card, snapshot: model.snapshot(for: card.symbol)) }
                    .buttonStyle(.plain)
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
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack { Text("总资产估值").font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.72)); Spacer(); Label("本机加密", systemImage: "lock.fill").font(.caption.weight(.semibold)).foregroundStyle(Theme.mint) }
            Text(value, format: .currency(code: "CNY").precision(.fractionLength(0)))
                .font(.system(size: 35, weight: .bold, design: .rounded)).monospacedDigit()
            HStack(spacing: 8) {
                Text("模拟当日盈亏") .foregroundStyle(.white.opacity(0.65))
                Text(gain, format: .currency(code: "CNY").precision(.fractionLength(0)))
                    .fontWeight(.bold).foregroundStyle(gain >= 0 ? Theme.mint : Theme.red)
                Spacer()
                Text("+1.84%").font(.caption.weight(.bold)).foregroundStyle(Theme.mint).padding(.horizontal, 9).padding(.vertical, 5).background(Theme.mint.opacity(0.14), in: Capsule())
            }.font(.caption)
            Chart(portfolioTrend) { point in
                AreaMark(x: .value("日", point.day), y: .value("估值", point.value))
                    .foregroundStyle(LinearGradient(colors: [Theme.mint.opacity(0.32), .clear], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("日", point.day), y: .value("估值", point.value)).foregroundStyle(Theme.mint).lineStyle(.init(lineWidth: 2.5, lineCap: .round))
            }
            .chartXAxis(.hidden).chartYAxis(.hidden).frame(height: 82)
        }
        .padding(20)
        .background(LinearGradient(colors: [Color(red: 0.11, green: 0.25, blue: 0.25), Theme.surface], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(.white.opacity(0.08)))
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
                        AICandidatePlanCard(snapshot: snapshot)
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

/// Preview-only placeholder. Production values must come from the authenticated AI service with cited data.
private struct AICandidatePlanCard: View {
    let snapshot: MarketSnapshot
    private var upOne: Double { snapshot.lastPrice * 1.03 }
    private var downOne: Double { snapshot.lastPrice * 0.95 }
    private var upTwo: Double { snapshot.lastPrice * 1.07 }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Label("AI 分阶段候选", systemImage: "sparkles").font(.headline).foregroundStyle(Theme.mint)
                Spacer()
                Text("演示 · 未连接服务").font(.caption.weight(.bold)).foregroundStyle(.orange)
            }
            Text("以下数字仅用于展示 AI 返回后的界面格式，不是对 " + snapshot.name + " 的真实建议。")
                .font(.caption).foregroundStyle(Theme.muted)
            CandidateStage(number: 1, condition: "若上涨至 ¥" + upOne.formatted(.number.precision(.fractionLength(2))), action: "候选：加仓 100 股", tone: Theme.mint)
            CandidateStage(number: 2, condition: "若下跌至 ¥" + downOne.formatted(.number.precision(.fractionLength(2))), action: "候选：减仓 100 股", tone: .orange)
            CandidateStage(number: 3, condition: "若上涨至 ¥" + upTwo.formatted(.number.precision(.fractionLength(2))), action: "候选：再加仓 100 股", tone: .blue)
            Text("真实模式会同时显示模型依据、数据来源、生成时间、风险与置信度；触发后只提醒复核，不会自动下单。")
                .font(.caption2).foregroundStyle(Theme.muted)
        }
        .padding(18)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.mint.opacity(0.25)))
    }
}

private struct CandidateStage: View {
    let number: Int; let condition: String; let action: String; let tone: Color
    var body: some View {
        HStack(spacing: 12) {
            Text(String(number)).font(.caption.weight(.bold)).foregroundStyle(Theme.canvas).frame(width: 25, height: 25).background(tone, in: Circle())
            VStack(alignment: .leading, spacing: 3) { Text(condition).font(.subheadline.weight(.semibold)).foregroundStyle(.white); Text(action).font(.caption.weight(.medium)).foregroundStyle(tone) }
            Spacer()
            Text("待复核").font(.caption2.weight(.bold)).foregroundStyle(Theme.muted)
        }
    }
}

private struct DetailHero: View {
    let snapshot: MarketSnapshot; let action: Recommendation
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack { Text(snapshot.symbol).font(.caption).foregroundStyle(Theme.muted); Spacer(); Text(action.rawValue).font(.caption.weight(.bold)).foregroundStyle(Theme.mint).padding(.horizontal, 9).padding(.vertical, 5).background(Theme.mint.opacity(0.15), in: Capsule()) }
            Text(snapshot.lastPrice, format: .number.precision(.fractionLength(2))).font(.system(size: 38, weight: .bold, design: .rounded)).foregroundStyle(.white).monospacedDigit()
            Text(snapshot.changePercent.formatted(.number.sign(strategy: .always()).precision(.fractionLength(2))) + "% 今日").font(.headline).foregroundStyle(snapshot.changePercent >= 0 ? Theme.red : Theme.mint)
            Chart(portfolioTrend) { point in LineMark(x: .value("日", point.day), y: .value("走势", point.value)).foregroundStyle(snapshot.changePercent >= 0 ? Theme.red : Theme.mint).lineStyle(.init(lineWidth: 2.5)) }.chartXAxis(.hidden).chartYAxis(.hidden).frame(height: 130)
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
    var body: some View { NavigationStack { ZStack { Theme.canvas.ignoresSafeArea(); ScrollView { VStack(alignment: .leading, spacing: 18) { SectionTitle(title: "账户与持仓", subtitle: "本机优先 · 只读授权"); DetailSection(title: "券商连接") { Label("中信证券：等待官方只读授权接口", systemImage: "lock.shield.fill").foregroundStyle(.white); Text("不会收集交易密码，也不会模拟登录或抓取券商页面。") .font(.caption).foregroundStyle(Theme.muted) }; DetailSection(title: "本机持仓（演示）") { ForEach(model.portfolio.positions) { position in HStack { VStack(alignment: .leading) { Text(position.name).foregroundStyle(.white); Text(position.symbol).font(.caption).foregroundStyle(Theme.muted) }; Spacer(); Text(String(position.quantity) + " 股").font(.subheadline.weight(.semibold)).foregroundStyle(.white) } } } }.padding(20) } }.navigationTitle("持仓") } }
}

struct WatchlistView: View {
    @EnvironmentObject private var model: AppModel
    @State private var symbol = ""
    var body: some View { NavigationStack { ZStack { Theme.canvas.ignoresSafeArea(); VStack(spacing: 16) { HStack { TextField("例如 000001.SZ", text: $symbol).textFieldStyle(.plain).padding(14).background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 14)); Button("加入") { model.addWatchlist(symbol: symbol); symbol = "" }.buttonStyle(.borderedProminent).tint(Theme.mint).foregroundStyle(Theme.canvas) }.padding(.horizontal, 20); List { if model.portfolio.watchlist.isEmpty { Text("尚未添加自选股").foregroundStyle(Theme.muted).listRowBackground(Theme.canvas) } else { ForEach(model.portfolio.watchlist, id: \.self) { item in Text(item).foregroundStyle(.white).listRowBackground(Theme.surface) }.onDelete { model.portfolio.watchlist.remove(atOffsets: $0) } } }.scrollContentBackground(.hidden) } }.navigationTitle("自选股") } }
}

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showPrivacy = false
    var body: some View { NavigationStack { ZStack { Theme.canvas.ignoresSafeArea(); ScrollView { VStack(alignment: .leading, spacing: 18) { SectionTitle(title: "设置", subtitle: "风险、提醒与数据边界"); DetailSection(title: "AI 分析服务") { HStack { Label("服务状态", systemImage: model.aiServiceURL.isEmpty ? "circle.dashed" : "circle.fill").foregroundStyle(model.aiServiceURL.isEmpty ? Theme.muted : Theme.mint); Spacer(); Text(model.aiServiceURL.isEmpty ? "未连接" : "待验证").font(.caption.weight(.bold)).foregroundStyle(model.aiServiceURL.isEmpty ? Theme.muted : .orange) }; TextField("后端地址，例如 https://api.example.com", text: $model.aiServiceURL).padding(12).background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 12)); Toggle("启用 AI 候选分析", isOn: $model.aiAnalysisEnabled).tint(Theme.mint).foregroundStyle(.white); Label("OpenAI API Key 仅在服务端配置", systemImage: "lock.shield.fill").font(.caption).foregroundStyle(Theme.muted); Text("启用后，App 仅向你的后端发送必要的行情与持仓摘要，由后端调用 OpenAI 生成候选建议。") .font(.caption).foregroundStyle(Theme.muted) }; DetailSection(title: "风险与提醒") { HStack { Text("风险偏好").foregroundStyle(.white); Spacer(); Text("均衡").foregroundStyle(Theme.mint) }; Divider(); Stepper("日内变动阈值：" + model.notificationThreshold.formatted(.number.precision(.fractionLength(1))) + "%", value: $model.notificationThreshold, in: 1...15, step: 0.5).foregroundStyle(.white); Button("允许价格/风险提醒") { Task { await model.requestNotifications() } }.buttonStyle(.bordered).tint(Theme.mint) }; DetailSection(title: "数据与隐私") { HStack { Text("存储方式").foregroundStyle(.white); Spacer(); Text("本机加密优先").foregroundStyle(Theme.muted) }; HStack { Text("行情提供方").foregroundStyle(.white); Spacer(); Text("Tushare 网关（待配置）").foregroundStyle(Theme.muted) }; Button("查看数据授权说明") { showPrivacy = true }.foregroundStyle(Theme.mint) }; DetailSection(title: "使用边界") { Text("仅供个人使用；不构成证券投资咨询、投资建议或收益承诺。请独立判断并承担投资风险。") .font(.caption).foregroundStyle(Theme.muted); Text("本 App 不提供自动交易功能。") .font(.caption).foregroundStyle(Theme.muted) } }.padding(20) } }.navigationTitle("设置").sheet(isPresented: $showPrivacy) { PrivacySheet() } } }
}

private struct PrivacySheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View { NavigationStack { ZStack { Theme.canvas.ignoresSafeArea(); ScrollView { Text("持仓、偏好与提醒规则设计为加密保存在设备本机。中信证券仅在其提供正式、只读授权能力后才可连接；不会要求交易密码。行情通过受控网关获取，网关不应持久化持仓。") .foregroundStyle(.white).padding(20) } }.navigationTitle("数据授权说明").toolbar { ToolbarItem { Button("完成") { dismiss() }.foregroundStyle(Theme.mint) } } } }
}
