import { COACH_TOOLS } from "../_shared/coach_tools.ts";
import { HttpError } from "../_shared/supabase.ts";
import { assert, assertEquals, assertRejects } from "../_shared/test_helpers.ts";
import {
  createOpenAIMessage,
  DEFAULT_OPENAI_BASE_URL,
  fromChatCompletion,
  toChatMessages,
} from "./openai_compat.ts";
import { coachModel, coachProvider } from "./provider.ts";
import type { CreateMessageParams } from "./types.ts";

const params: CreateMessageParams = {
  model: "gemini-3.5-flash-lite",
  max_tokens: 1500,
  betas: ["server-side-fallback-2026-07-01"],
  fallbacks: "default",
  output_config: { effort: "medium" },
  system: "SYSTEM",
  tools: COACH_TOOLS,
  messages: [
    { role: "user", content: "How was my sleep?" },
    {
      role: "assistant",
      content: [
        { type: "thinking", thinking: "hidden" },
        { type: "text", text: "Let me look." },
        { type: "tool_use", id: "t1", name: "get_daily_metrics", input: { start_date: "a" } },
      ],
    },
    {
      role: "user",
      content: [{ type: "tool_result", tool_use_id: "t1", content: '{"days":[]}' }],
    },
  ],
};

Deno.test("requests map system, tools, tool calls and tool results to chat messages", () => {
  assertEquals(toChatMessages(params.system, params.messages), [
    { role: "system", content: "SYSTEM" },
    { role: "user", content: "How was my sleep?" },
    {
      role: "assistant",
      content: "Let me look.",
      tool_calls: [{
        id: "t1",
        type: "function",
        function: { name: "get_daily_metrics", arguments: '{"start_date":"a"}' },
      }],
    },
    { role: "tool", tool_call_id: "t1", content: '{"days":[]}' },
  ]);
});

Deno.test("responses map to text, tool use and stop reasons", () => {
  const tools = fromChatCompletion({
    choices: [{
      finish_reason: "tool_calls",
      message: {
        content: null,
        tool_calls: [
          { id: "c1", function: { name: "compare_periods", arguments: '{"metric":"steps"}' } },
          { function: { name: "get_daily_metrics", arguments: { start_date: "x" } } },
          { id: "c3", function: { name: "get_daily_metrics", arguments: "not json" } },
          { id: "c4", function: {} },
        ],
      },
    }],
  });
  assertEquals(tools, {
    stop_reason: "tool_use",
    content: [
      {
        type: "tool_use",
        id: "c1",
        name: "compare_periods",
        input: { metric: "steps" },
        openai_call: {
          id: "c1",
          function: { name: "compare_periods", arguments: '{"metric":"steps"}' },
        },
      },
      {
        type: "tool_use",
        id: "call_1",
        name: "get_daily_metrics",
        input: { start_date: "x" },
        openai_call: {
          id: "call_1",
          function: { name: "get_daily_metrics", arguments: { start_date: "x" } },
        },
      },
      {
        type: "tool_use",
        id: "c3",
        name: "get_daily_metrics",
        input: {},
        openai_call: {
          id: "c3",
          function: { name: "get_daily_metrics", arguments: "not json" },
        },
      },
    ],
  });
  assertEquals(
    fromChatCompletion({ choices: [{ finish_reason: "stop", message: { content: "Hi" } }] }),
    { stop_reason: "end_turn", content: [{ type: "text", text: "Hi" }] },
  );
  assertEquals(
    fromChatCompletion({ choices: [{ finish_reason: "length", message: { content: "Cut" } }] })
      .stop_reason,
    "max_tokens",
  );
});

Deno.test("the adapter posts to the configured endpoint with the key and maps errors", async () => {
  const seen: { url: string; init?: RequestInit }[] = [];
  let status = 200;
  let body: unknown = { choices: [{ finish_reason: "stop", message: { content: "Done" } }] };
  const fetcher = ((url: string, init?: RequestInit) => {
    seen.push({ url: String(url), init });
    return Promise.resolve(
      typeof body === "string" ? new Response(body, { status }) : Response.json(body, { status }),
    );
  }) as typeof fetch;
  const env = (name: string) => name === "COACH_OPENAI_API_KEY" ? "test-key" : undefined;
  const create = createOpenAIMessage(env, fetcher);

  assertEquals((await create(params)).content, [{ type: "text", text: "Done" }]);
  assertEquals(seen[0].url, `${DEFAULT_OPENAI_BASE_URL}/chat/completions`);
  assertEquals(new Headers(seen[0].init?.headers).get("authorization"), "Bearer test-key");
  const sent = JSON.parse(String(seen[0].init?.body));
  assertEquals(sent.model, "gemini-3.5-flash-lite");
  assertEquals(sent.tools[0].function.name, "get_daily_metrics");
  assertEquals(sent.tools[0].function.parameters, COACH_TOOLS[0].input_schema);
  assert(!("betas" in sent) && !("fallbacks" in sent));

  status = 429;
  await assertRejects(() => create(params), "coach_busy");
  status = 500;
  body = { error: { message: "private provider text" } };
  await assertRejects(() => create(params), "coach_unavailable");
  status = 200;
  body = "not json";
  await assertRejects(() => create(params), "coach_unavailable");
  body = { choices: [] };
  await assertRejects(() => create(params), "coach_unavailable");

  const offline = createOpenAIMessage(
    env,
    (() => Promise.reject(new TypeError("network"))) as typeof fetch,
  );
  await assertRejects(() => offline(params), "coach_unavailable");
  const keyless = createOpenAIMessage(() => undefined, fetcher);
  await assertRejects(() => keyless(params), "coach_unavailable");

  const custom = createOpenAIMessage(
    (name) =>
      ({ COACH_OPENAI_API_KEY: "k", COACH_OPENAI_BASE_URL: "http://localhost:11434/v1/" })[name],
    fetcher,
  );
  body = { choices: [{ finish_reason: "stop", message: { content: "Local" } }] };
  await custom(params);
  assertEquals(seen.at(-1)?.url, "http://localhost:11434/v1/chat/completions");
});

Deno.test("the provider switch defaults to Anthropic and picks matching models", () => {
  const env = (values: Record<string, string>) => (name: string) => values[name];
  assertEquals(coachProvider(env({})), "anthropic");
  assertEquals(coachModel(env({})), "claude-sonnet-5-5");
  assertEquals(coachProvider(env({ COACH_PROVIDER: " OpenAI " })), "openai");
  assertEquals(coachModel(env({ COACH_PROVIDER: "openai" })), "gemini-3.5-flash-lite");
  assertEquals(
    coachModel(env({ COACH_PROVIDER: "openai", COACH_MODEL: "qwen2.5:7b" })),
    "qwen2.5:7b",
  );
  assert(new HttpError(429, "coach_busy").status === 429);
});

Deno.test("tool calls go back exactly as received, keeping Gemini thought signatures", () => {
  const call = {
    id: "g1",
    type: "function",
    function: { name: "get_daily_metrics", arguments: '{"end_date":"b","start_date":"a"}' },
    extra_content: { google: { thought_signature: "opaque-signature" } },
  };
  const reply = fromChatCompletion({
    choices: [{ finish_reason: "tool_calls", message: { content: null, tool_calls: [call] } }],
  });
  const chat = toChatMessages("SYSTEM", [
    { role: "user", content: "Q" },
    { role: "assistant", content: reply.content },
    { role: "user", content: [{ type: "tool_result", tool_use_id: "g1", content: "{}" }] },
  ]);
  assertEquals(chat[2], { role: "assistant", content: null, tool_calls: [call] });
  assertEquals(chat[3], { role: "tool", tool_call_id: "g1", content: "{}" });
});

Deno.test("the first call must use a tool; after tool results the model may answer", async () => {
  const sent: Record<string, unknown>[] = [];
  const fetcher = ((_url: string, init?: RequestInit) => {
    sent.push(JSON.parse(String(init?.body)));
    return Promise.resolve(
      Response.json({ choices: [{ finish_reason: "stop", message: { content: "ok" } }] }),
    );
  }) as typeof fetch;
  const create = createOpenAIMessage(() => "key", fetcher);
  await create({ ...params, messages: [{ role: "user", content: "How was my sleep?" }] });
  await create(params);
  assertEquals(sent.map((body) => body.tool_choice), ["required", "auto"]);
});
