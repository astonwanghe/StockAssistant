import test from "node:test";
import assert from "node:assert/strict";
import { extractChatCompletionText, extractOutputText, validateAdvice, validateAdviceRequest } from "../src/advice.mjs";

const market = { lastPrice: 6.2, freshness: "delayed", evidence: [{ title: "趋势", source: "测试" }], news: [] };

test("rejects stale or unsupported market input", () => {
  assert.equal(validateAdviceRequest({ symbol: "600000.SH", market: { ...market, freshness: "stale" } }), "行情数据过期，拒绝生成候选计划。");
  assert.equal(validateAdviceRequest({ symbol: "600000.SH", market }), null);
});

test("requires risks and valid quantities in model output", () => {
  const advice = { summary: "候选计划", confidence: "medium", stages: [{ trigger: "above", target_price: 6.5, action: "add", quantity: 100, rationale: "趋势证据" }], evidence: ["趋势"], risks: ["波动风险"], data_limitations: ["延迟数据"] };
  assert.equal(validateAdvice(advice), null);
  assert.equal(validateAdvice({ ...advice, risks: [] }), "模型未提供风险提示。");
});

test("extracts output text from Responses API output", () => {
  assert.equal(extractOutputText({ output: [{ content: [{ type: "output_text", text: "{}" }] }] }), "{}");
});

test("extracts JSON text from DeepSeek chat completion output", () => {
  assert.equal(extractChatCompletionText({ choices: [{ message: { content: "{}" } }] }), "{}");
});
