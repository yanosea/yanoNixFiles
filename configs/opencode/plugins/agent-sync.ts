// OpenCode 2.0.32 plugin. Runs the session-start chores of the other agent clis,
// detached, so a session never waits on them or sees their output.
import { Plugin } from "@opencode/plugin"
import { spawn } from "node:child_process"
import { existsSync, readFileSync, unwatchFile, watchFile } from "node:fs"
import { homedir } from "node:os"
import { join } from "node:path"

// agy skips its own hooks once ~30 plugins are loaded, so opencode runs these
export const SCRIPTS = [
  ".gemini/config/scripts/sync-mcp-servers.sh",
  ".gemini/config/scripts/sync-plugins.sh",
  ".config/opencode/scripts/sync-plugins.sh",
]
// the background service outlives sessions, so the first prompt of a session
// stands in for its start, and sessions close together share one run
export const INTERVAL = 10 * 60_000
export const LOCK = ".cache/agent-sync/run.lock"
// sync-plugins.sh leaves the plugins.conf review here; the service is long-lived,
// so each text reaches the agent once per process, not every session
export const NOTICE = ".cache/antigravity-plugin-sync/notice.txt"
// the opencode-side review, written by the opencode sync script
export const OPENCODE_NOTICE = ".cache/opencode-plugin-sync/notice.txt"

// one shell runs the scripts in turn; a run already holding the lock (another
// opencode process) wins, and a lock left by a killed run expires in an hour.
// mkdir, not flock: macOS has no flock
const RUNNER = `lock=$1; shift
mkdir -p "$(dirname "$lock")" 2>/dev/null
[ -n "$(find "$lock" -maxdepth 0 -mmin +60 2>/dev/null)" ] && rmdir "$lock" 2>/dev/null
mkdir "$lock" 2>/dev/null || exit 0
trap 'rmdir "$lock" 2>/dev/null' EXIT
for script; do bash "$script" </dev/null >/dev/null 2>&1; done`

export function detached(lock: string, paths: string[]) {
  try {
    spawn("bash", ["-c", RUNNER, "agent-sync", lock, ...paths], { detached: true, stdio: "ignore" })
      .on("error", () => {})
      .unref()
  } catch {}
}

export function chores(run = detached, home = homedir(), now = Date.now) {
  const seen = new Set<string>()
  let last = -Infinity
  return (sessionID: string) => {
    if (seen.has(sessionID)) return
    seen.add(sessionID)
    if (now() - last < INTERVAL) return
    last = now()
    const paths = SCRIPTS.map((script) => join(home, script)).filter((path) => existsSync(path))
    if (paths.length) run(join(home, LOCK), paths)
  }
}

// each file has its own last text, so a change in one does not repeat the other
export function notices(home = homedir()) {
  const last = new Map<string, string>()
  return (): string | undefined => {
    const changed: string[] = []
    for (const file of [NOTICE, OPENCODE_NOTICE]) {
      let text = ""
      try {
        text = readFileSync(join(home, file), "utf8").trim()
      } catch {}
      if (!text || last.get(file) === text) continue
      last.set(file, text)
      changed.push(text)
    }
    return changed.length ? changed.join("\n\n") : undefined
  }
}

// the live files the tuis rewrite outside a session; the watcher saves each at
// once, with its own lock so two files of one target do not overlap
export function saveTargets(home = homedir(), env: Record<string, string | undefined> = process.env) {
  const config = env.XDG_CONFIG_HOME || join(home, ".config")
  const grok = env.GROK_HOME || join(home, ".config/grok")
  const codex = env.CODEX_HOME || join(home, ".config/codex")
  return [
    {
      lock: ".cache/agent-sync/save-cli.lock",
      script: ".config/opencode/scripts/save-cli.sh",
      files: [join(config, "opencode/cli.json")],
    },
    {
      lock: ".cache/agent-sync/save-quota-settings.lock",
      script: ".config/opencode/scripts/save-quota-settings.sh",
      files: [join(config, "opencode/opencode-quota/settings.jsonc")],
    },
    {
      lock: ".cache/agent-sync/save-antigravity.lock",
      script: ".gemini/config/scripts/save-settings.sh",
      files: [join(home, ".gemini/antigravity-cli/settings.json")],
    },
    {
      lock: ".cache/agent-sync/save-grok.lock",
      script: ".config/grok/hooks/save-config.sh",
      files: [join(grok, "config.toml"), join(grok, "pager.toml")],
    },
    {
      lock: ".cache/agent-sync/save-codex.lock",
      script: ".config/codex/hooks/save-config.sh",
      files: [join(codex, "config.toml")],
    },
  ]
}

// watchFile polls, so an atomic rename (opencode's cli.json) is still seen.
// each target saves once on start to pick up edits made while the service was
// down; failures stay silent, as a save is a background chore.
// shortcut: a change while a save holds its lock waits for the next change or
// service start; upgrade to a queued save if settings change faster than a run
export function watchSaves(
  run = detached,
  home = homedir(),
  env: Record<string, string | undefined> = process.env,
  interval = 1000,
) {
  const stops: (() => void)[] = []
  for (const target of saveTargets(home, env)) {
    const script = join(home, target.script)
    if (!existsSync(script)) continue
    const lock = join(home, target.lock)
    const save = () => {
      try {
        run(lock, [script])
      } catch {}
    }
    for (const file of target.files) {
      try {
        const listener = (curr: { mtimeMs: number; size: number }, prev: { mtimeMs: number; size: number }) => {
          if (!curr || !prev) return
          if (curr.mtimeMs !== prev.mtimeMs || curr.size !== prev.size) save()
        }
        const watcher = watchFile(file, { interval }, listener)
        watcher.unref?.()
        stops.push(() => {
          try {
            unwatchFile(file, listener)
          } catch {}
        })
      } catch {}
    }
    save()
  }
  return () => {
    for (const stop of stops) stop()
  }
}

export default Plugin.define({
  id: "agent-sync",
  async setup(ctx, watch = watchSaves) {
    try {
      watch()
    } catch {}
    const start = chores()
    const notice = notices()
    await ctx.session.hook("prompt", (event) => {
      start(event.sessionID)
    })
    await ctx.session.hook("context", (event) => {
      const text = notice()
      if (text) event.system.push({ type: "text", text })
    })
  },
})
