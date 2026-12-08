// Shared by server.ts and tui.ts. Plain functions only, so tests can import it.

export const API = "https://openrouter.ai/api/v1"
// Inference keys read both routes, so the management key never reaches opencode.
export const KEYS = [
  { label: "normal", env: "OPENROUTER_API_KEY" },
  { label: "premium", env: "OPENROUTER_PREMIUM_API_KEY" },
] as const
export const TITLE = "[OpenRouter]"

type Key = { limit: number; remaining: number; month: number; day: number; week: number }
type Budget = { limit: number; spent: number; remaining: number }
export type Status = {
  balance: number | string
  // the workspace budget, shared by both keys; absent when none is set
  total?: Budget
  keys: { label: string; value: Key | string }[]
}

const money = (value: number) => `$${value.toFixed(2)}`
const number = (value: unknown) => typeof value === "number" && Number.isFinite(value) ? value : undefined

// GET /key: limit is null on an uncapped key, which this setup never has.
export function parseKey(body: unknown): Key | undefined {
  const data = (body as any)?.data
  const limit = number(data?.limit), remaining = number(data?.limit_remaining)
  const month = number(data?.usage_monthly), day = number(data?.usage_daily), week = number(data?.usage_weekly)
  if (limit === undefined || remaining === undefined || month === undefined || day === undefined || week === undefined) return undefined
  return { limit, remaining, month, day, week }
}

// GET /key also lists the workspace budgets; the tightest one stops requests first.
export function parseWorkspace(body: unknown): Budget | undefined {
  const budgets = (body as any)?.data?.budgets
  if (!Array.isArray(budgets)) return undefined
  let tightest: Budget | undefined
  for (const item of budgets) {
    if (item?.scope !== "workspace") continue
    const limit = number(item.limit_usd), spent = number(item.spend_usd), remaining = number(item.remaining_usd)
    if (limit === undefined || spent === undefined || remaining === undefined) continue
    if (!tightest || remaining < tightest.remaining) tightest = { limit, spent, remaining }
  }
  return tightest
}

// GET /credits: both totals are lifetime, so the balance is their difference.
export function parseCredits(body: unknown) {
  const data = (body as any)?.data
  const total = number(data?.total_credits), used = number(data?.total_usage)
  return total === undefined || used === undefined ? undefined : total - used
}

// The sidebar is 42 columns with padding, so rows stay under 38.
export function formatStatus(status: Status) {
  const lines = [TITLE, `${"Balance".padEnd(10)}${typeof status.balance === "number" ? money(status.balance) : `unavailable (${status.balance})`}`]
  // share left, drawn like opencode-quota's Go rows
  const bar = (label: string, remaining: number, limit: number) => {
    const left = limit > 0 ? Math.min(1, Math.max(0, remaining / limit)) : 0
    const filled = Math.round(left * 20)
    lines.push(`${label.padEnd(8)}${"█".repeat(filled)}${"░".repeat(20 - filled)} ${`${Math.round(left * 100)}%`.padStart(4)}`)
  }
  if (status.total) {
    bar("total", status.total.remaining, status.total.limit)
    lines.push(`  used ${money(status.total.spent)} / ${money(status.total.limit)}`)
  }
  for (const { label, value } of status.keys) {
    if (typeof value === "string") {
      lines.push(`${label.padEnd(10)}unavailable (${value})`)
      continue
    }
    bar(label, value.remaining, value.limit)
    lines.push(`  used ${money(value.month)} / ${money(value.limit)}`)
    lines.push(`  today ${money(value.day)}  week ${money(value.week)}`)
  }
  return lines
}

class HttpError extends Error {
  constructor(readonly status: number) {
    super(`HTTP ${status}`)
  }
}

// Name only: a message could echo the request, and with it the key.
const reason = (error: unknown) => error instanceof HttpError ? error.message
  : error instanceof Error && error.name === "TimeoutError" ? "timeout" : "request failed"

export async function fetchStatus(env: Record<string, string | undefined> = process.env, request: typeof fetch = fetch): Promise<Status> {
  const get = async (path: string, key: string) => {
    const response = await request(`${API}${path}`, {
      headers: { Authorization: `Bearer ${key}`, Accept: "application/json" },
      signal: AbortSignal.timeout(15_000),
    })
    if (!response.ok) throw new HttpError(response.status)
    return response.json()
  }
  let total: Budget | undefined
  const keys = await Promise.all(KEYS.map(async ({ label, env: name }) => {
    const key = env[name]
    if (!key) return { label, value: "no key" }
    try {
      const body = await get("/key", key)
      total ??= parseWorkspace(body)
      return { label, value: parseKey(body) ?? "bad response" }
    } catch (error) {
      return { label, value: reason(error) }
    }
  }))
  const key = KEYS.map(({ env: name }) => env[name]).find(Boolean)
  let balance: number | string = "no key"
  if (key) {
    try {
      balance = parseCredits(await get("/credits", key)) ?? "bad response"
    } catch (error) {
      balance = reason(error)
    }
  }
  return { balance, ...(total ? { total } : {}), keys }
}

// A Standard Schema that passes the value through, like console-budget's.
const object = {
  "~standard": {
    version: 1 as const,
    vendor: "openrouter-budget",
    validate: (value: unknown) => value && typeof value === "object" && !Array.isArray(value)
      ? { value: value as Record<string, unknown> }
      : { issues: [{ message: "must be an object" }] },
  },
}
export const StatusRpc = {
  id: "yanosea.openrouter-budget",
  events: {},
  methods: { lines: { input: object, output: object } },
}
