// OpenCode 2.4.5 server half. The keys live in the server's environment, so the
// TUI asks here over RPC, as console-budget does.
import { Plugin } from "@opencode/plugin"
import { fetchStatus, formatStatus, StatusRpc } from "./budget.ts"

// Every sidebar shares one read a minute.
const TTL = 60_000

export default Plugin.define({
  id: "openrouter-budget.server",
  async setup(ctx) {
    let cached: { at: number; value: Promise<string[]> } | undefined
    // Awaited so the RPC exists before the TUI's first call is routed.
    await ctx.rpc.register(StatusRpc, {
      lines: async () => {
        if (!cached || Date.now() - cached.at >= TTL) {
          cached = { at: Date.now(), value: fetchStatus().then(formatStatus) }
        }
        return { lines: await cached.value }
      },
    })
  },
})
