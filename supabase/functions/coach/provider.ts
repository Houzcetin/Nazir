/** Which model API the coach uses. Unset keeps Anthropic (Claude). */
export type CoachProvider = "anthropic" | "openai";

export const DEFAULT_MODELS: Record<CoachProvider, string> = {
  anthropic: "claude-sonnet-5-5",
  // Gemini's free tier through its OpenAI-compatible endpoint.
  openai: "gemini-3.5-flash-lite",
};

export function coachProvider(env: (name: string) => string | undefined): CoachProvider {
  return env("COACH_PROVIDER")?.trim().toLowerCase() === "openai" ? "openai" : "anthropic";
}

export function coachModel(env: (name: string) => string | undefined): string {
  return env("COACH_MODEL")?.trim() || DEFAULT_MODELS[coachProvider(env)];
}
