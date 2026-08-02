# Stock Assistant 开发约定

## 项目结构

- `ios/`：SwiftUI iPhone 客户端与共享 Swift 核心逻辑。
- `backend/`：Node.js AI 候选计划服务；不保存用户持仓。
- `backend/.env`：仅本机/部署环境使用的密钥与网络配置，已被 Git 忽略。不得读取、打印或提交此文件。

## 常用命令

从项目根目录执行：

```sh
# iOS 核心规则检查
cd ios && CLANG_MODULE_CACHE_PATH=/private/tmp/stockassistant-module-cache swift run StockAssistantChecks

# 后端单元测试
cd backend && npm test

# 启动本地 AI 后端（自动读取 backend/.env）
cd backend && npm start

# 启动 macOS 竖版预览，仅用于查看 SwiftUI 界面
cd ios && ./scripts/run-macos-preview.sh
```

## 安全与数据边界

- DeepSeek、Tushare 等令牌只能保存在后端环境变量或 iOS Keychain；绝不能写入源码、日志、测试快照或 Git。
- 客户端不能持有 DeepSeek API Key。它只保存自有后端地址和可选的后端客户端令牌。
- 持仓由用户手动录入和更新；禁止接入模拟登录、网页抓取或交易凭证。
- 后端不得持久化用户持仓、交易记录或请求体；日志不得包含密钥、Authorization 请求头或完整持仓。
- 变更 `.env.example` 可以，变更真实 `backend/.env` 前须由用户明确提供实际配置值。

## 投资建议边界

- 这是个人决策辅助工具：不得自动下单、发送交易请求、承诺收益或把候选计划表述为保证性指令。
- `RecommendationEngine` 是安全闸门。行情过期、缺失、停牌、证据不足或证据冲突时，必须降级为 `insufficient`（暂不建议）。
- AI 只能归纳已提供的结构化行情、新闻和手动持仓，且输出必须符合 `backend/src/advice.mjs` 的 JSON Schema。
- 分阶段价格/数量只能作为带证据、风险、时间戳和置信度的候选计划返回；每次变更都需保留“非自动交易”提示。

## 实现与验证要求

- 新增行情/券商提供方时实现既有 Provider 协议，并为每条数据附来源和更新时间。
- 未配置或无法验证真实行情时必须返回不可用状态，禁止回退为演示价格、伪造趋势或任意其他证券的报价。
- 修改 AI 请求或响应 Schema 时，同步更新 `backend/src/advice.mjs`、后端测试及 iOS 解码模型。
- 修改建议规则时，至少覆盖数据过期、高波动和证据不足的测试情形。
- 任何 iOS 业务逻辑改动后运行 `StockAssistantChecks`；任何后端改动后运行 `npm test`。
- 保持 iPhone 优先的竖版界面；macOS 预览只是开发验证，不能替代真机测试。
