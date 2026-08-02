const actionValues = new Set(["add", "reduce", "hold"]);
const triggerValues = new Set(["above", "below"]);

export const adviceSchema = {
  type: "object",
  additionalProperties: false,
  required: ["summary", "confidence", "stages", "evidence", "risks", "data_limitations"],
  properties: {
    summary: { type: "string", maxLength: 600 },
    confidence: { type: "string", enum: ["low", "medium", "high"] },
    stages: {
      type: "array", maxItems: 3,
      items: {
        type: "object", additionalProperties: false,
        required: ["trigger", "target_price", "action", "quantity", "rationale"],
        properties: {
          trigger: { type: "string", enum: ["above", "below"] },
          target_price: { type: "number" },
          action: { type: "string", enum: ["add", "reduce", "hold"] },
          quantity: { type: "integer", minimum: 0 },
          rationale: { type: "string", maxLength: 400 }
        }
      }
    },
    evidence: { type: "array", items: { type: "string" }, maxItems: 8 },
    risks: { type: "array", items: { type: "string" }, minItems: 1, maxItems: 8 },
    data_limitations: { type: "array", items: { type: "string" }, minItems: 1, maxItems: 5 }
  }
};

export function validateAdviceRequest(value) {
  if (!value || typeof value !== "object") return "请求体必须是 JSON 对象。";
  if (typeof value.symbol !== "string" || value.symbol.length > 24) return "缺少有效证券代码。";
  if (!value.market || typeof value.market !== "object") return "缺少市场快照。";
  if (!Number.isFinite(value.market.lastPrice) || value.market.lastPrice <= 0) return "市场价格无效。";
  if (value.market.freshness === "stale") return "行情数据过期，拒绝生成候选计划。";
  if (!Array.isArray(value.market.evidence) || value.market.evidence.length === 0) return "缺少可核验证据。";
  if (!Array.isArray(value.market.news)) return "缺少资讯字段。";
  if (value.position && (!Number.isInteger(value.position.quantity) || value.position.quantity < 0)) return "持仓数量无效。";
  return null;
}

export function validateAdvice(value) {
  if (!value || typeof value !== "object") return "模型没有返回 JSON 对象。";
  if (typeof value.summary !== "string" || value.summary.length === 0) return "模型摘要无效。";
  if (!["low", "medium", "high"].includes(value.confidence)) return "模型置信度无效。";
  if (!Array.isArray(value.stages) || value.stages.length > 3) return "模型阶段计划无效。";
  if (!Array.isArray(value.risks) || value.risks.length === 0) return "模型未提供风险提示。";
  if (!Array.isArray(value.data_limitations) || value.data_limitations.length === 0) return "模型未披露数据局限。";
  for (const stage of value.stages) {
    if (!stage || !triggerValues.has(stage.trigger) || !actionValues.has(stage.action)) return "模型阶段动作无效。";
    if (!Number.isFinite(stage.target_price) || stage.target_price <= 0) return "模型阶段价格无效。";
    if (!Number.isInteger(stage.quantity) || stage.quantity < 0) return "模型阶段数量无效。";
    if (stage.action !== "hold" && stage.quantity === 0) return "加减仓阶段必须包含数量。";
    if (typeof stage.rationale !== "string" || stage.rationale.length === 0) return "模型阶段缺少依据。";
  }
  return null;
}

export function extractOutputText(response) {
  if (typeof response.output_text === "string" && response.output_text.length > 0) return response.output_text;
  for (const item of response.output ?? []) {
    for (const content of item.content ?? []) {
      if ((content.type === "output_text" || content.type === "text") && typeof content.text === "string") return content.text;
    }
  }
  return null;
}

export function extractChatCompletionText(response) {
  const content = response?.choices?.[0]?.message?.content;
  if (typeof content === "string" && content.length > 0) return content;
  if (Array.isArray(content)) {
    return content.map((item) => typeof item?.text === "string" ? item.text : "").join("") || null;
  }
  return null;
}

export function buildInstructions() {
  return [
    "You analyze one A-share security for a private decision-support application.",
    "Use only the market snapshot, news, evidence, position, and risk profile supplied by the user.",
    "Return candidate scenarios, never a guaranteed outcome and never an order execution instruction.",
    "You may include at most three numeric staged candidates. Each must state a rationale grounded in supplied evidence.",
    "If evidence is conflicting or insufficient, return zero stages, low confidence, and explain why in data_limitations.",
    "Never invent sources, news, prices, portfolio values, or regulatory claims.",
    "Always include material downside risks and a data limitation."
  ].join(" ");
}
