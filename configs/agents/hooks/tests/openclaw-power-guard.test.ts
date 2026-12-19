import { describe, expect, test } from "bun:test"
import plugin, { decide } from "../bridges/openclaw-power-guard/index.ts"

describe("OpenClaw power guard", () => {
  test("asks every time before powering off, rebooting, hibernating or suspending yanoNixOs", () => {
    for (const command of [
      "yano-nixos-power off",
      "yano-nixos-power reboot",
      "yano-nixos-power hibernate",
      "yano-nixos-power suspend",
      "ssh yanosea@192.168.11.3 'sudo -n /run/current-system/sw/bin/systemctl suspend'",
      "sudo poweroff",
      "systemctl reboot",
    ]) {
      const result: any = decide({ toolName: "exec", params: { command } })
      expect(result.requireApproval.title).toContain("yanoNixOs")
      expect(result.requireApproval.description).toContain(command)
      expect(result.requireApproval.allowedDecisions).toEqual(["allow-once", "deny"])
      expect(result.requireApproval.severity).toBe("critical")
      expect(result.requireApproval.pluginId).toBe("power-guard")
    }
  })
  test("lets the wake and unrelated commands through", () => {
    for (const command of ["yano-nixos-power on", "git status", "ssh yanosea@192.168.11.3 uptime"]) {
      expect(decide({ toolName: "exec", params: { command } })).toBeUndefined()
    }
    expect(decide({ toolName: "read", params: { path: "reboot" } })).toBeUndefined()
  })
  test("asks from every shell tool", () => {
    for (const toolName of ["exec", "bash", "process", "code_execution"]) {
      expect((decide({ toolName, params: { command: "yano-nixos-power off" } }) as any)?.requireApproval).toBeDefined()
      expect((decide({ toolName, params: { command: "sudo poweroff" } }) as any)?.requireApproval).toBeDefined()
    }
  })
  test("fails closed when the call cannot be read", () => {
    const params = { get command() { throw new Error("broken") } }
    expect(decide({ toolName: "exec", params } as any))
      .toEqual({ block: true, blockReason: "Power guard could not evaluate this tool call." })
  })
  test("registers one before_tool_call hook", async () => {
    const handlers = new Map<string, Function>()
    plugin.register({ on(name: string, fn: Function) { handlers.set(name, fn) } } as any)
    expect([...handlers.keys()]).toEqual(["before_tool_call"])
    expect(await handlers.get("before_tool_call")!({ toolName: "exec", params: { command: "yano-nixos-power on" } })).toBeUndefined()
  })
})
