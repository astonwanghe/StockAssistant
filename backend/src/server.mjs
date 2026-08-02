import http from "node:http";
import { randomUUID } from "node:crypto";
import { buildInstructions, extractChatCompletionText, validateAdvice, validateAdviceRequest } from "./advice.mjs";

const port = Number(process.env.PORT ?? 8787);
const apiKey = process.env.DEEPSEEK_API_KEY;
const model = process.env.DEEPSEEK_MODEL ?? "deepseek-v4-flash";
const tushareToken = process.env.TUSHARE_TOKEN;
const clientToken = process.env.AI_SERVICE_TOKEN;
const recentRequests = new Map();
const proxyConfigured = Boolean(process.env.HTTPS_PROXY || process.env.HTTP_PROXY || process.env.ALL_PROXY || process.env.https_proxy || process.env.http_proxy || process.env.all_proxy);

function describeDeepSeekConnectionError(error) {
  const cause = error instanceof Error && error.cause instanceof Error ? error.cause : undefined;
  const code = typeof cause?.code === "string" ? cause.code : "";
  if (code === "ECONNREFUSED") return "无法连接 DeepSeek API：本机代理拒绝了连接。请启动代理，或清除 HTTP_PROXY、HTTPS_PROXY 和 ALL_PROXY 后重启后端。";
  if (code === "ENOTFOUND") return "无法解析 DeepSeek API 域名。请检查 DNS 或代理配置。";
  if (code === "ETIMEDOUT" || code === "UND_ERR_CONNECT_TIMEOUT") return "连接 DeepSeek API 超时。请检查网络、代理或防火墙。";
  if (error instanceof Error && error.name === "TimeoutError") return "DeepSeek API 请求超时。请检查网络后重试。";
  return "无法连接 DeepSeek API。请检查服务器能否访问 https://api.deepseek.com，以及 DNS、代理和防火墙设置。";
}

function writeJson(response, status, body) {
  response.writeHead(status, { "content-type": "application/json; charset=utf-8", "cache-control": "no-store", "access-control-allow-origin": "*", "access-control-allow-headers": "content-type, authorization" });
  response.end(JSON.stringify(body));
}

function allowRequest(remoteAddress) {
  const now = Date.now();
  const windowStart = now - 60_000;
  const requests = (recentRequests.get(remoteAddress) ?? []).filter((time) => time > windowStart);
  if (requests.length >= 5) return false;
  requests.push(now);
  recentRequests.set(remoteAddress, requests);
  return true;
}

async function readBody(request) {
  let body = "";
  for await (const chunk of request) {
    body += chunk;
    if (body.length > 100_000) throw new Error("请求过大。");
  }
  return JSON.parse(body);
}

function tushareDate(date) {
  const parts = new Intl.DateTimeFormat("en-CA", { timeZone: "Asia/Shanghai", year: "numeric", month: "2-digit", day: "2-digit" }).formatToParts(date);
  const value = Object.fromEntries(parts.filter((part) => part.type !== "literal").map((part) => [part.type, part.value]));
  return value.year + value.month + value.day;
}

function rowsFromTushare(response) {
  if (response?.code !== 0) throw new Error("Tushare 请求失败：" + (response?.msg || "未知错误。"));
  const fields = response?.data?.fields;
  const items = response?.data?.items;
  if (!Array.isArray(fields) || !Array.isArray(items)) return [];
  return items.map((item) => Object.fromEntries(fields.map((field, index) => [field, item[index]])));
}

async function callTushare(apiName, params) {
  const response = await fetch("https://api.tushare.pro", {
    method: "POST",
    signal: AbortSignal.timeout(30_000),
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ api_name: apiName, token: tushareToken, params, fields: "ts_code,trade_date,close,pct_chg" })
  });
  const raw = await response.json().catch(() => null);
  if (!response.ok) throw new Error("Tushare HTTP " + response.status + "。" );
  return rowsFromTushare(raw);
}

function daysSinceTradeDate(tradeDate) {
  if (typeof tradeDate !== "string" || !/^\d{8}$/.test(tradeDate)) return 99;
  const date = Date.UTC(Number(tradeDate.slice(0, 4)), Number(tradeDate.slice(4, 6)) - 1, Number(tradeDate.slice(6, 8)));
  return Math.floor((Date.now() - date) / 86_400_000);
}

function buildMarketSnapshot(symbol, apiName, rows) {
  const usable = rows.filter((row) => Number.isFinite(Number(row.close)) && Number(row.close) > 0);
  if (usable.length === 0) return null;
  const latest = usable[0];
  const closes = usable.map((row) => Number(row.close));
  const percentages = usable.map((row) => Number(row.pct_chg)).filter(Number.isFinite);
  const average = (values) => values.reduce((sum, value) => sum + value, 0) / values.length;
  const average5 = average(closes.slice(0, Math.min(5, closes.length)));
  const average20 = average(closes.slice(0, Math.min(20, closes.length)));
  const meanChange = percentages.length ? average(percentages.slice(0, Math.min(20, percentages.length))) : 0;
  const variance = percentages.length ? average(percentages.slice(0, Math.min(20, percentages.length)).map((value) => (value - meanChange) ** 2)) : 0;
  const trendScore = Math.max(0, Math.min(100, Math.round(50 + (Number(latest.close) >= average5 ? 12 : -12) + (Number(latest.close) >= average20 ? 15 : -15) + (Number(latest.pct_chg) >= 0 ? 5 : -5))));
  const freshness = daysSinceTradeDate(latest.trade_date) > 5 ? "数据过期" : "延迟数据";
  const capturedAt = new Date().toISOString();
  return {
    symbol,
    name: symbol === "SPX" ? "标普500指数" : symbol,
    lastPrice: Number(latest.close),
    changePercent: Number(latest.pct_chg) || 0,
    trendScore,
    volatilityPercent: Math.round(Math.sqrt(variance) * Math.sqrt(252) * 100) / 100,
    freshness,
    source: "Tushare · " + apiName + " · 交易日收盘价",
    asOf: new Date(Date.UTC(Number(latest.trade_date.slice(0, 4)), Number(latest.trade_date.slice(4, 6)) - 1, Number(latest.trade_date.slice(6, 8)), 7)).toISOString(),
    evidence: [
      { id: randomUUID(), kind: "趋势", title: "近 5 日均线", detail: "最新收盘价" + (Number(latest.close) >= average5 ? "不低于" : "低于") + "近 5 日均价。", source: "Tushare " + apiName, capturedAt },
      { id: randomUUID(), kind: "趋势", title: "近 20 日趋势", detail: "最新收盘价" + (Number(latest.close) >= average20 ? "不低于" : "低于") + "近 20 日均价；趋势评分 " + trendScore + "。", source: "Tushare " + apiName, capturedAt }
    ],
    news: []
  };
}

async function fetchTushareSnapshot(symbol) {
  const normalized = symbol.trim().toUpperCase();
  const endDate = tushareDate(new Date());
  const start = new Date();
  start.setUTCDate(start.getUTCDate() - 120);
  const startDate = tushareDate(start);
  const apiNames = normalized === "SPX" ? ["index_global"] : ["daily", "fund_daily"];
  for (const apiName of apiNames) {
    const rows = await callTushare(apiName, { ts_code: normalized, start_date: startDate, end_date: endDate });
    const snapshot = buildMarketSnapshot(normalized, apiName, rows);
    if (snapshot) return snapshot;
  }
  return null;
}

async function generateAdvice(payload) {
  let response;
  try {
    response = await fetch("https://api.deepseek.com/chat/completions", {
      method: "POST",
      signal: AbortSignal.timeout(45_000),
      headers: { "content-type": "application/json", authorization: "Bearer " + apiKey },
      body: JSON.stringify({
        model,
        messages: [
          { role: "system", content: buildInstructions() },
          { role: "user", content: JSON.stringify(payload) }
        ],
        thinking: { type: "disabled" },
        response_format: { type: "json_object" },
        stream: false
      })
    });
  } catch (error) {
    console.error("DeepSeek connection failed", { code: error?.cause?.code ?? "unknown" });
    throw new Error(describeDeepSeekConnectionError(error));
  }
  const rawText = await response.text();
  let raw;
  try {
    raw = JSON.parse(rawText);
  } catch {
    console.error("DeepSeek returned non-JSON response", { status: response.status, contentType: response.headers.get("content-type") });
    throw new Error("DeepSeek API 返回了非 JSON 响应（HTTP " + response.status + "）。请检查代理是否拦截或替换了 HTTPS 响应。");
  }
  if (!response.ok) {
    const type = typeof raw?.error?.type === "string" ? " / " + raw.error.type : "";
    const message = typeof raw?.error?.message === "string" ? raw.error.message : "未知上游错误。";
    console.error("DeepSeek API rejected request", { status: response.status, type: raw?.error?.type ?? "unknown" });
    throw new Error("DeepSeek API 错误（HTTP " + response.status + type + "）：" + message);
  }
  const text = extractChatCompletionText(raw);
  if (!text) throw new Error("DeepSeek 未返回可读取的文本。");
  let advice;
  try { advice = JSON.parse(text); } catch { throw new Error("DeepSeek 返回的候选计划不是 JSON。") }
  const validationError = validateAdvice(advice);
  if (validationError) throw new Error(validationError);
  return { ...advice, model, generated_at: new Date().toISOString(), mode: "candidate_only" };
}

const server = http.createServer(async (request, response) => {
  const url = new URL(request.url ?? "/", "http://127.0.0.1");
  if (request.method === "OPTIONS") return writeJson(response, 204, {});
  if (request.method === "GET" && url.pathname === "/health") {
    return writeJson(response, 200, { status: "ok", provider: "DeepSeek", deepseek_configured: Boolean(apiKey), model, tushare_configured: Boolean(tushareToken), proxy_configured: proxyConfigured });
  }
  if (request.method === "GET" && url.pathname === "/v1/market/snapshot") {
    if (clientToken && request.headers.authorization !== "Bearer " + clientToken) return writeJson(response, 401, { error: "未授权客户端。" });
    if (!tushareToken) return writeJson(response, 503, { error: "行情服务尚未配置 TUSHARE_TOKEN。" });
    const symbols = (url.searchParams.get("symbols") ?? "").split(",").map((symbol) => symbol.trim()).filter(Boolean).slice(0, 20);
    if (symbols.length === 0) return writeJson(response, 422, { error: "请提供至少一个证券代码。" });
    try {
      const snapshots = (await Promise.all(symbols.map(fetchTushareSnapshot))).filter(Boolean);
      return writeJson(response, 200, snapshots);
    } catch (error) {
      console.error("Tushare market request failed", { message: error instanceof Error ? error.message : "unknown" });
      return writeJson(response, 502, { error: error instanceof Error ? error.message : "行情服务请求失败。" });
    }
  }
  if (request.method !== "POST" || url.pathname !== "/v1/advice") return writeJson(response, 404, { error: "未找到接口。" });
  if (!allowRequest(request.socket.remoteAddress ?? "unknown")) return writeJson(response, 429, { error: "请求过于频繁，请稍后再试。" });
  if (clientToken && request.headers.authorization !== "Bearer " + clientToken) return writeJson(response, 401, { error: "未授权客户端。" });
  if (!apiKey) return writeJson(response, 503, { error: "AI 服务尚未配置 DEEPSEEK_API_KEY。" });
  try {
    const payload = await readBody(request);
    const requestError = validateAdviceRequest(payload);
    if (requestError) return writeJson(response, 422, { error: requestError });
    const advice = await generateAdvice(payload);
    return writeJson(response, 200, advice);
  } catch (error) {
    return writeJson(response, 502, { error: error instanceof Error ? error.message : "AI 服务发生未知错误。" });
  }
});

server.listen(port, () => console.log("Stock Assistant backend listening on http://127.0.0.1:" + port + " (proxy configured: " + proxyConfigured + ")"));
