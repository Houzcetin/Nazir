import { record } from "../_shared/google.ts";
import { HttpError } from "../_shared/supabase.ts";
import type {
  ContentBlock,
  CreateMessage,
  CreateMessageParams,
  Message,
  ModelMessage,
} from "./types.ts";

/** Gemini's OpenAI-compatible endpoint. Groq or a local Ollama work the same way. */
export const DEFAULT_OPENAI_BASE_URL = "https://generativelanguage.googleapis.com/v1beta/openai";
const TIMEOUT_MS = 30000;

type ChatMessage =
  | { role: "system" | "user"; content: string }
  | { role: "assistant"; content: string | null; tool_calls?: ToolCall[] }
  | { role: "tool"; tool_call_id: string; content: string };

interface ToolCall {
  id: string;
  type: "function";
  function: { name: string; arguments: string };
}

function text(blocks: ContentBlock[]): string {
  return blocks.filter((block) => block.type === "text" && typeof block.text === "string")
    .map((block) => block.text as string).join("\n");
}

/** Anthropic-shaped history to OpenAI chat messages. Thinking and other blocks are dropped. */
export function toChatMessages(system: string, messages: Message[]): ChatMessage[] {
  const out: ChatMessage[] = [{ role: "system", content: system }];
  for (const message of messages) {
    if (typeof message.content === "string") {
      out.push({ role: message.role, content: message.content });
      continue;
    }
    if (message.role === "assistant") {
      const calls: ToolCall[] = message.content
        .filter((block) => block.type === "tool_use")
        .map((block) => {
          // Echo the provider's call exactly as received. Gemini 3 attaches a
          // thought signature to it and rejects the next request without it.
          const raw = record(block.openai_call);
          if (Object.keys(raw).length) return { ...raw, type: "function" } as unknown as ToolCall;
          return {
            id: String(block.id),
            type: "function",
            function: { name: String(block.name), arguments: JSON.stringify(block.input ?? {}) },
          };
        });
      const content = text(message.content);
      out.push({
        role: "assistant",
        content: content || null,
        ...(calls.length ? { tool_calls: calls } : {}),
      });
      continue;
    }
    for (const block of message.content) {
      if (block.type === "tool_result") {
        out.push({
          role: "tool",
          tool_call_id: String(block.tool_use_id),
          content: typeof block.content === "string"
            ? block.content
            : JSON.stringify(block.content ?? null),
        });
      }
    }
    const content = text(message.content);
    if (content) out.push({ role: "user", content });
  }
  return out;
}

/**
 * The first model call of a question must read data with a tool, so the model
 * cannot answer with numbers it did not look up. Once tool results are in the
 * conversation, the model may answer.
 */
export function mustUseTool(messages: Message[]): boolean {
  const last = messages.at(-1);
  return !(last && Array.isArray(last.content) &&
    last.content.some((block) => block.type === "tool_result"));
}

export function toChatTools(tools: CreateMessageParams["tools"]) {
  return tools.map((tool) => ({
    type: "function" as const,
    function: { name: tool.name, description: tool.description, parameters: tool.input_schema },
  }));
}

function parseArguments(value: unknown): unknown {
  if (typeof value !== "string") return record(value);
  try {
    return record(JSON.parse(value));
  } catch {
    return {};
  }
}

/** OpenAI chat completion to the Anthropic-shaped message the handler expects. */
export function fromChatCompletion(body: unknown): ModelMessage {
  const choices = record(body).choices;
  const choice = record(Array.isArray(choices) ? choices[0] : null);
  const message = record(choice.message);
  const content: ContentBlock[] = [];
  if (typeof message.content === "string" && message.content.trim()) {
    content.push({ type: "text", text: message.content });
  }
  const calls = Array.isArray(message.tool_calls) ? message.tool_calls : [];
  calls.forEach((raw, index) => {
    const call = record(raw);
    const fn = record(call.function);
    if (typeof fn.name !== "string" || !fn.name) return;
    const id = typeof call.id === "string" && call.id ? call.id : `call_${index}`;
    content.push({
      type: "tool_use",
      id,
      name: fn.name,
      input: parseArguments(fn.arguments),
      // Kept opaque and sent back verbatim (thought signatures and other provider fields).
      openai_call: { ...call, id },
    });
  });
  if (!Object.keys(choice).length) throw new HttpError(502, "coach_unavailable");
  const finish = choice.finish_reason;
  const stop_reason = content.some((block) => block.type === "tool_use")
    ? "tool_use"
    : finish === "length"
    ? "max_tokens"
    : "end_turn";
  return { content, stop_reason };
}

export function createOpenAIMessage(
  env: (name: string) => string | undefined,
  fetcher: typeof fetch = fetch,
): CreateMessage {
  return async (params) => {
    const key = env("COACH_OPENAI_API_KEY")?.trim();
    if (!key) throw new HttpError(502, "coach_unavailable");
    const base = (env("COACH_OPENAI_BASE_URL")?.trim() || DEFAULT_OPENAI_BASE_URL).replace(
      /\/+$/,
      "",
    );
    let response: Response;
    try {
      response = await fetcher(`${base}/chat/completions`, {
        method: "POST",
        headers: { "Content-Type": "application/json", Authorization: `Bearer ${key}` },
        body: JSON.stringify({
          model: params.model,
          max_tokens: params.max_tokens,
          temperature: 0.2,
          messages: toChatMessages(params.system, params.messages),
          tools: toChatTools(params.tools),
          tool_choice: mustUseTool(params.messages) ? "required" : "auto",
        }),
        signal: AbortSignal.timeout(TIMEOUT_MS),
      });
    } catch {
      throw new HttpError(502, "coach_unavailable");
    }
    // Provider bodies stay out of logs and errors; only the status is reported.
    if (response.status === 429) {
      await response.body?.cancel();
      throw new HttpError(429, "coach_busy");
    }
    if (!response.ok) {
      await response.body?.cancel();
      console.warn(`coach provider ${response.status}`);
      throw new HttpError(502, "coach_unavailable");
    }
    let body: unknown;
    try {
      body = await response.json();
    } catch {
      throw new HttpError(502, "coach_unavailable");
    }
    return fromChatCompletion(body);
  };
}
