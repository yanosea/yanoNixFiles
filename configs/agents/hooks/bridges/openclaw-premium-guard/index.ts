// Native OpenClaw 2026.9.5 hook. The openclaw counterpart of the opencode
// premium-guard (configs/opencode/plugins/premium-guard): a premium helper runs
// only after a fresh approval in discord, and model overrides are refused.
type Event = { toolName?: unknown; params?: Record<string, unknown> }
type API = {
  on: (event: string, callback: (event: Event) => Promise<unknown>, options?: { priority?: number }) => void
}

// By role suffix, so main-* and dev-* share them (openclaw.nix helperRoles).
export const PREMIUM: Record<string, { model: string; role: string }> = {
  "premium-opus": { model: "openrouter-premium/anthropic/claude-opus-5.5", role: "planning and review, never edits" },
  "premium-opus-heavy": { model: "openrouter-premium/anthropic/claude-opus-5.5", role: "heavy implementation" },
  "premium-fable-architect": { model: "openrouter-premium/anthropic/claude-fable-5.2", role: "design decisions, never edits" },
}
const SHELL = new Set(["exec", "bash", "process", "code_execution"])
// The shell inherits the premium key, so a direct call could skip the
// approval. A pattern only raises the bar; the key's monthly cap is the backstop.
const PREMIUM_SHELL = /openrouter-premium|OPENROUTER_PREMIUM_API_KEY/

const clip = (value: unknown, max: number) => {
  const text = typeof value === "string" ? value.replace(/\s+/g, " ").trim() : ""
  return text.length > max ? `${text.slice(0, max - 1)}…` : text
}
const block = (blockReason: string) => ({ block: true, blockReason })

export function decide(event: Event) {
  try {
    const params = event.params ?? {}
    if (typeof event.toolName === "string" && SHELL.has(event.toolName)) {
      return PREMIUM_SHELL.test(JSON.stringify(params)) ? block("Premium-model access from the shell is not allowed; ask for a premium agent instead.") : undefined
    }
    if (event.toolName !== "sessions_spawn") return undefined
    if (params.model !== undefined && params.model !== "") return block("Model overrides are not allowed; pick an agent instead.")
    const agent = typeof params.agentId === "string" ? params.agentId : ""
    const role = Object.keys(PREMIUM).sort((a, b) => b.length - a.length).find((key) => agent.endsWith(`-${key}`))
    if (!role) return undefined
    return {
      // A child inherits the caller's thinking, which may be none; opus 5.5
      // and fable 5.2 reject disabled thinking, so a premium child thinks high.
      params: { ...params, thinking: params.thinking || "high" },
      requireApproval: {
        title: clip(`Premium agent: ${agent}`, 80),
        description: clip([
          `Role: ${PREMIUM[role].role}`,
          `Model: ${PREMIUM[role].model}`,
          "Billing: OpenRouter, charged to the premium key",
          `Reason: ${clip(params.task, 240) || "not given"}`,
        ].join("\n"), 512),
        severity: "critical",
        allowedDecisions: ["allow-once", "deny"],
        pluginId: "premium-guard",
      },
    }
  } catch {
    return block("Premium guard could not evaluate this tool call.")
  }
}

export default {
  id: "premium-guard",
  name: "Premium guard",
  description: "Approval for premium helpers and no model overrides",
  register(api: API) {
    api.on("before_tool_call", async (event) => decide(event), { priority: 100 })
  },
}
