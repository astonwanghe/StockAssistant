# Stock Assistant

个人使用的 A 股决策辅助原型（iOS 17+）。App 与服务端已分离：

- `ios/`：SwiftUI iPhone App。在 Xcode 中打开 `ios/Package.swift`，选择 `StockAssistant` scheme 后运行。
- `backend/`：Node.js AI 分析服务。

## 安全边界

- 不自动下单、不保存交易密码、不承诺收益。
- 中信证券接入仅接受官方 OAuth/令牌式只读授权；当前实现会明确返回“等待官方接入”，不含模拟登录或抓取。
- 生产行情通过自有安全网关接入；Tushare token 和券商 token 不会被编译进 App。
- 默认展示的是演示行情，卡片会显示数据来源和时间。

## 后端契约

`ios/Sources/StockAssistantCore/TushareGatewayProvider` 会调用受控网关的 `GET /v1/market/snapshot?symbols=...`，响应为 `MarketSnapshot` 数组。网关负责保护 Tushare 密钥、校验许可和设置数据延迟标记，且不得持久化持仓。

## AI 分析后端

后端位于 `backend/`，使用 Node.js 内置 HTTP 服务，无需安装依赖。复制 `backend/.env.example` 为 `backend/.env`，在服务器环境中设置 `OPENAI_API_KEY`，再执行：

```sh
cd backend
npm start
```

若服务器通过本地代理访问 OpenAI，请在 `backend/.env` 设置 `HTTPS_PROXY`、`HTTP_PROXY`、`ALL_PROXY` 为代理实际监听地址。代理支持会由 `npm start` 在 Node 启动前启用；代理端口因软件而异，示例中的 `7890` 不是固定值。

- `GET /health`：检查后端和模型配置，不泄露 Key。
- `POST /v1/advice`：提交已验证的单股市场快照、可选持仓与风险偏好；返回最多三档 AI 候选计划及其证据、风险和数据局限。
- Key 仅可存在后端环境变量；iPhone 只能配置后端地址，不能配置 OpenAI Key。
