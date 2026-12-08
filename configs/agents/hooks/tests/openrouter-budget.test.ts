import { afterAll, describe, expect, test } from "bun:test"
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs"
import { join } from "node:path"
import { tmpdir } from "node:os"
import { fetchStatus, formatStatus, parseCredits, parseKey, parseWorkspace } from "../../../opencode/plugins/openrouter-budget/budget.ts"

const root = join(import.meta.dir, "../../../opencode/plugins/openrouter-budget")
const key = (extra = {}) => ({ data: { limit: 80, limit_remaining: 70, usage_monthly: 10, usage_daily: 1.5, usage_weekly: 4, ...extra } })
const env = { OPENROUTER_API_KEY: "normal-key", OPENROUTER_PREMIUM_API_KEY: "premium-key" }
const respond = (routes: Record<string, unknown>) => {
  const seen: { url: string; auth: string }[] = []
  const request = (async (url: string, init: any) => {
    seen.push({ url, auth: init.headers.Authorization })
    const path = new URL(url).pathname.replace("/api/v1", "")
    const body = routes[`${path} ${init.headers.Authorization}`] ?? routes[path]
    if (typeof body === "number") return new Response("{}", { status: body })
    if (body instanceof Error) throw body
    return Response.json(body)
  }) as unknown as typeof fetch
  return { request, seen }
}

describe("parse", () => {
  test("reads a capped key and the balance", () => {
    expect(parseKey(key())).toEqual({ limit: 80, remaining: 70, month: 10, day: 1.5, week: 4 })
    expect(parseKey(key({ limit: null }))).toBeUndefined()
    expect(parseKey({})).toBeUndefined()
    expect(parseCredits({ data: { total_credits: 10, total_usage: 2.5 } })).toBe(7.5)
    expect(parseCredits({ data: { total_credits: "10" } })).toBeUndefined()
  })
  test("takes the tightest workspace budget and skips the key's own", () => {
    const budget = (scope: string, limit: number, spent: number) =>
      ({ scope, limit_usd: limit, spend_usd: spent, remaining_usd: limit - spent })
    expect(parseWorkspace({ data: { budgets: [budget("key_limit", 100, 99), budget("workspace", 100, 30), budget("workspace", 10, 5)] } }))
      .toEqual({ limit: 10, spent: 5, remaining: 5 })
    expect(parseWorkspace({ data: { budgets: [budget("key_limit", 100, 1)] } })).toBeUndefined()
    expect(parseWorkspace(key())).toBeUndefined()
  })
})

describe("format", () => {
  test("shows the balance and each key in under 38 columns", () => {
    const lines = formatStatus({ balance: 9.5, keys: [
      { label: "normal", value: { limit: 80, remaining: 70, month: 10, day: 1.5, week: 4 } },
      { label: "premium", value: "HTTP 401" },
    ] })
    expect(lines).toEqual([
      "[OpenRouter]",
      "Balance   $9.50",
      "normal  ██████████████████░░  88%",
      "  used $10.00 / $80.00",
      "  today $1.50  week $4.00",
      "premium   unavailable (HTTP 401)",
    ])
    for (const line of lines) expect(line.length).toBeLessThan(38)
    // the shared workspace budget comes before the keys
    expect(formatStatus({ balance: 9.5, total: { limit: 100, spent: 75, remaining: 25 }, keys: [] }).slice(2))
      .toEqual([`total   ${"█".repeat(5)}${"░".repeat(15)}  25%`, "  used $75.00 / $100.00"])
    // overspent keys clamp to an empty bar
    expect(formatStatus({ balance: 0, keys: [{ label: "premium", value: { limit: 20, remaining: -1, month: 21, day: 0, week: 0 } }] })[2])
      .toBe(`premium ${"░".repeat(20)}   0%`)
    expect(formatStatus({ balance: "timeout", keys: [] })[1]).toBe("Balance   unavailable (timeout)")
    for (const line of formatStatus({ balance: "bad response", keys: [{ label: "premium", value: "no key" }] })) {
      expect(line.length).toBeLessThan(38)
    }
  })
})

describe("fetch", () => {
  test("reads each key with itself and the balance with the first key", async () => {
    const workspace = { budgets: [{ scope: "workspace", limit_usd: 100, spend_usd: 12, remaining_usd: 88 }] }
    const { request, seen } = respond({
      "/key Bearer normal-key": key(workspace),
      "/key Bearer premium-key": key({ limit: 20, usage_monthly: 2 }),
      "/credits": { data: { total_credits: 10, total_usage: 1 } },
    })
    const status = await fetchStatus(env, request)
    expect(status.balance).toBe(9)
    expect(status.total).toEqual({ limit: 100, spent: 12, remaining: 88 })
    expect(status.keys.map((item) => typeof item.value === "string" ? item.value : item.value.limit)).toEqual([80, 20])
    expect(seen.find((item) => item.url.endsWith("/credits"))?.auth).toBe("Bearer normal-key")
  })
  test("names a missing key and a failure without echoing the request", async () => {
    const { request } = respond({ "/key": 401, "/credits": new Error("Bearer premium-key leaked") })
    const status = await fetchStatus({ OPENROUTER_PREMIUM_API_KEY: "premium-key" }, request)
    expect(status.keys).toEqual([
      { label: "normal", value: "no key" },
      { label: "premium", value: "HTTP 401" },
    ])
    expect(status.balance).toBe("request failed")
    expect(await fetchStatus({}, request)).toEqual({ balance: "no key", keys: [
      { label: "normal", value: "no key" },
      { label: "premium", value: "no key" },
    ] })
  })
})

describe("server", () => {
  const dir = mkdtempSync(join(tmpdir(), "openrouter-budget-"))
  afterAll(() => rmSync(dir, { recursive: true, force: true }))
  writeFileSync(join(dir, "fixture.ts"), "export const Plugin = { define: (value: any) => value }\n")
  const source = readFileSync(join(root, "server.ts"), "utf8")
    .replace(`from "@opencode/plugin"`, `from ${JSON.stringify(join(dir, "fixture.ts"))}`)
    .replace(`from "./budget.ts"`, `from ${JSON.stringify(join(root, "budget.ts"))}`)
  expect(source).not.toContain(`"@opencode/plugin"`)
  writeFileSync(join(dir, "server.ts"), source)

  test("shares one read a minute", async () => {
    const saved = { fetch: globalThis.fetch, normal: process.env.OPENROUTER_API_KEY, premium: process.env.OPENROUTER_PREMIUM_API_KEY }
    let calls = 0
    globalThis.fetch = (async () => { calls++; return Response.json(key()) }) as unknown as typeof fetch
    process.env.OPENROUTER_API_KEY = "normal-key"
    delete process.env.OPENROUTER_PREMIUM_API_KEY
    try {
      const plugin = (await import(join(dir, `server.ts?${Math.random()}`))).default
      let handlers: any
      await plugin.setup({ rpc: { register: async (definition: any, value: any) => {
        expect(definition.id).toBe("yanosea.openrouter-budget"); handlers = value } } })
      const [first] = await Promise.all([handlers.lines({}), handlers.lines({}), handlers.lines({})])
      expect(first.lines[0]).toBe("[OpenRouter]")
      expect(first.lines).toContain("premium   unavailable (no key)")
      // one /key for normal and one /credits
      expect(calls).toBe(2)
    } finally {
      globalThis.fetch = saved.fetch
      for (const [name, value] of [["OPENROUTER_API_KEY", saved.normal], ["OPENROUTER_PREMIUM_API_KEY", saved.premium]] as const) {
        if (value === undefined) delete process.env[name]
        else process.env[name] = value
      }
    }
  })
})
