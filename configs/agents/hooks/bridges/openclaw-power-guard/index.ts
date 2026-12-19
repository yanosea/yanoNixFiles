// Native OpenClaw 2026.11.6 hook. Shutdown, reboot, hibernate and suspend of
// yanoNixOs from an agent wait for a fresh approval in discord; waking it
// (`on`) needs none.
type Event = { toolName?: unknown; params?: Record<string, unknown> }
type API = {
  on: (event: string, callback: (event: Event) => Promise<unknown>, options?: { priority?: number }) => void
}

const SHELL = new Set(["exec", "bash", "process", "code_execution"])
// A pattern only raises the bar; the limited sudoers rule on yanoNixOs is the
// boundary that stops anything else.
const POWER_ACTION = /\byano-nixos-power\s+(?:off|reboot|hibernate|suspend)\b|\b(?:poweroff|reboot|hibernate|suspend|shutdown|halt)\b/i

const clip = (value: unknown, max: number) => {
  const text = typeof value === "string" ? value.replace(/\s+/g, " ").trim() : ""
  return text.length > max ? `${text.slice(0, max - 1)}…` : text
}
const block = (blockReason: string) => ({ block: true, blockReason })

export function decide(event: Event) {
  try {
    if (typeof event.toolName !== "string" || !SHELL.has(event.toolName)) return undefined
    const params = event.params ?? {}
    if (!POWER_ACTION.test(JSON.stringify(params))) return undefined
    return {
      requireApproval: {
        title: clip("Power action on yanoNixOs", 80),
        description: clip([
          `Tool: ${event.toolName}`,
          `Call: ${JSON.stringify(params)}`,
        ].join("\n"), 512),
        severity: "critical",
        allowedDecisions: ["allow-once", "deny"],
        pluginId: "power-guard",
      },
    }
  } catch {
    return block("Power guard could not evaluate this tool call.")
  }
}

export default {
  id: "power-guard",
  name: "Power guard",
  description: "Approval before an agent powers off, reboots, hibernates or suspends yanoNixOs",
  register(api: API) {
    api.on("before_tool_call", async (event) => decide(event), { priority: 100 })
  },
}
