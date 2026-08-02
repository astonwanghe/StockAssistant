import http from "node:http";
import { adviceSchema, buildInstructions, extractOutputText, validateAdvice, validateAdviceRequest } from "./advice.mjs";

const port = Number(process.env.PORT ?? 8787);
const apiKey = process.env.OPENAI_API_KEY;
const model = process.env.OPENAI_MODEL ?? "gpt-5.6-terra";
const clientToken = process.env.AI_SERVICE_TOKEN;
const recentRequests = new Map();
const proxyConfigured = Boolean(process.env.HTTPS_PROXY || process.env.HTTP_PROXY || process.env.ALL_PROXY || process.env.https_proxy || process.env.http_proxy || process.env.all_proxy);

function describeOpenAIConnectionError(error) {
  const cause = error instanceof Error && error.cause instanceof Error ? error.cause : undefined;
  const code = typeof cause?.code === "string" ? cause.code : "";
  if (code === "ECONNREFUSED") return "无法连接 OpenAI API：本机代理拒绝了连接。请启动代理，或清除 HTTP_PROXY、HTTPS_PROXY 和 ALL_PROXY 后重启后端。";
  if (code === "ENOTFOUND") return "无法解析 OpenAI API 域名。请检查 DNS 或代理配置。";
  if (code === "ETIMEDOUT" || code === "UND_ERR_CONNECT_TIMEOUT") return "连接 OpenAI API 超时。请检查网络、代理或防火墙。";
  if (error instanceof Error && error.name === "TimeoutError") return "OpenAI API 请求超时。请检查网络后重试。";
  return "无法连接 OpenAI API。请检查服务器能否访问 https://api.openai.com，以及 DNS、代理和防火墙设置。";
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

async function generateAdvice(payload) {
  let response;
  try {
    response = await fetch("https://api.openai.com/v1/responses", {
      method: "POST",
      signal: AbortSignal.timeout(45_000),
      headers: { "content-type": "application/json", authorization: "Bearer " + apiKey },
      body: JSON.stringify({
        model,
        store: false,
        reasoning: { effort: "medium" },
        instructions: buildInstructions(),
        input: JSON.stringify(payload),
        text: { format: { type: "json_schema", name: "staged_stock_candidate", strict: true, schema: adviceSchema } }
      })
    });
  } catch (error) {
    console.error("OpenAI connection failed", { code: error?.cause?.code ?? "unknown" });
    throw new Error(describeOpenAIConnectionError(error));
  }
  const rawText = await response.text();
  let raw;
  try {
    raw = JSON.parse(rawText);
  } catch {
    console.error("OpenAI returned non-JSON response", { status: response.status, contentType: response.headers.get("content-type") });
    throw new Error("OpenAI API 返回了非 JSON 响应（HTTP " + response.status + "）。请检查代理是否拦截或替换了 HTTPS 响应。");
  }
  if (!response.ok) {
    const type = typeof raw?.error?.type === "string" ? " / " + raw.error.type : "";
    const message = typeof raw?.error?.message === "string" ? raw.error.message : "未知上游错误。";
    console.error("OpenAI API rejected request", { status: response.status, type: raw?.error?.type ?? "unknown" });
    throw new Error("OpenAI API 错误（HTTP " + response.status + type + "）：" + message);
  }
  const text = extractOutputText(raw);
  if (!text) throw new Error("OpenAI 未返回可读取的文本。");
  let advice;
  try { advice = JSON.parse(text); } catch { throw new Error("OpenAI 返回的候选计划不是 JSON。") }
  const validationError = validateAdvice(advice);
  if (validationError) throw new Error(validationError);
  return { ...advice, model, generated_at: new Date().toISOString(), mode: "candidate_only" };
}

const server = http.createServer(async (request, response) => {
  if (request.method === "OPTIONS") return writeJson(response, 204, {});
  if (request.method === "GET" && request.url === "/health") {
    return writeJson(response, 200, { status: "ok", openai_configured: Boolean(apiKey), model, proxy_configured: proxyConfigured });
  }
  if (request.method !== "POST" || request.url !== "/v1/advice") return writeJson(response, 404, { error: "未找到接口。" });
  if (!allowRequest(request.socket.remoteAddress ?? "unknown")) return writeJson(response, 429, { error: "请求过于频繁，请稍后再试。" });
  if (clientToken && request.headers.authorization !== "Bearer " + clientToken) return writeJson(response, 401, { error: "未授权客户端。" });
  if (!apiKey) return writeJson(response, 503, { error: "AI 服务尚未配置 OPENAI_API_KEY。" });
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
