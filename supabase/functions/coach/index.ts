import { createMessage as anthropicMessage } from "./anthropic.ts";
import { handler } from "./handler.ts";
import { createOpenAIMessage } from "./openai_compat.ts";
import { coachProvider } from "./provider.ts";

const env = (name: string) => Deno.env.get(name);
const createMessage = coachProvider(env) === "openai" ? createOpenAIMessage(env) : anthropicMessage;

Deno.serve((req) => handler(req, { createMessage }));
