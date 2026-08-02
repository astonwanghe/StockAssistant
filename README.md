# Stock Assistant

个人使用的 A 股决策辅助原型（iOS 17+）。App 与服务端已分离：

- `ios/`：SwiftUI iPhone App。在 Xcode 中打开 `ios/Package.swift`，选择 `StockAssistant` scheme 后运行。
- `backend/`：Node.js AI 分析服务。

## 安全边界

- 不自动下单、不保存交易密码、不承诺收益。
- 持仓由用户手动录入成本价与当前数量，并可在实际买卖后随时更新；App 不连接券商账户、不收集交易密码。
- 行情通过自有安全网关接入；Tushare token 不会被编译进 App。
- 未配置行情服务时，App 不显示虚构的价格、趋势或估值；每个真实快照都会显示来源和时间。

## 后端契约

`ios/Sources/StockAssistantCore/TushareGatewayProvider` 会调用受控网关的 `GET /v1/market/snapshot?symbols=...`，响应为 `MarketSnapshot` 数组。后端以 `TUSHARE_TOKEN` 调用 Tushare：A 股/基金优先使用日线，`SPX` 使用标普 500 国际指数日线。数据是交易日收盘/延迟行情，绝不标注为实时；网关不得持久化持仓。

## AI 分析后端

后端位于 `backend/`，使用 Node.js 内置 HTTP 服务，无需安装依赖。复制 `backend/.env.example` 为 `backend/.env`，在服务器环境中设置 `DEEPSEEK_API_KEY`，再执行：

```sh
cd backend
npm start
```

若服务器通过本地代理访问 DeepSeek，请在 `backend/.env` 设置 `HTTPS_PROXY`、`HTTP_PROXY`、`ALL_PROXY` 为代理实际监听地址。代理支持会由 `npm start` 在 Node 启动前启用；代理端口因软件而异，示例中的 `7890` 不是固定值。

- `GET /health`：检查 DeepSeek 后端和模型配置，不泄露 Key。
- `GET /v1/market/snapshot?symbols=600036.SH,SPX`：返回 Tushare 真实交易日快照；需设置 `TUSHARE_TOKEN`。
- `POST /v1/advice`：提交已验证的单股市场快照、可选持仓与风险偏好；返回最多三档 AI 候选计划及其证据、风险和数据局限。
- 默认模型为 `deepseek-v4-flash`，通过 DeepSeek Chat Completions 兼容接口调用。
- Key 仅可存在后端环境变量；iPhone 只能配置后端地址，不能配置 DeepSeek Key。

在 App 的“设置”中填写该后端的 HTTPS 地址；同一地址供真实行情和 AI 候选服务使用。iPhone 访问局域网开发服务时应使用 Mac 的局域网地址，生产环境应使用 HTTPS，不要填写 `127.0.0.1`。
