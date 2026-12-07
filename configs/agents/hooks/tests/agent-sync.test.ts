import { afterAll, describe, expect, test } from "bun:test"
import {
  cpSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  statSync,
  symlinkSync,
  utimesSync,
  writeFileSync,
} from "node:fs"
import { join } from "node:path"
import { tmpdir } from "node:os"

const dir = mkdtempSync(join(tmpdir(), "agent-sync-"))
afterAll(() => rmSync(dir, { recursive: true, force: true }))
writeFileSync(join(dir, "fixture.ts"), "export const Plugin = { define: (value: any) => value }\n")
const source = readFileSync(join(import.meta.dir, "../../../opencode/plugins/agent-sync.ts"), "utf8")
  .replace(`from "@opencode/plugin"`, `from ${JSON.stringify(join(dir, "fixture.ts"))}`)
expect(source).not.toContain(`"@opencode/plugin"`)
writeFileSync(join(dir, "agent-sync.ts"), source)
const plugin = await import(join(dir, "agent-sync.ts"))

const home = join(dir, "home")
for (const script of plugin.SCRIPTS.slice(0, 2)) {
  mkdirSync(join(home, script, ".."), { recursive: true })
  writeFileSync(join(home, script), "")
}
const waitFor = async (check: () => boolean) => {
  for (let i = 0; i < 50 && !check(); i++) await Bun.sleep(100)
  return check()
}

// the opencode sync script, run with a fake PATH: real jq, date, sed and friends, a
// fake curl that serves fixtures by URL, and a gh that is never logged in
const fixtures = join(import.meta.dir, "fixtures")
const script = join(import.meta.dir, "../../../opencode/scripts/sync-plugins.sh")
const bash = Bun.which("bash")!
const fakeBin = join(dir, "bin")
mkdirSync(fakeBin)
for (const tool of ["awk", "basename", "cat", "date", "grep", "head", "jq", "mkdir", "mv", "rm", "sed", "sort", "stat", "touch"]) {
  const real = Bun.which(tool)
  if (real) symlinkSync(real, join(fakeBin, tool))
}
writeFileSync(
  join(fakeBin, "curl"),
  `#!${bash}
url="\${@: -1}"
echo "$url" >>"$FAKE_LOG"
[ -z "\${FAKE_CURL_FAIL:-}" ] || exit 22
case "$url" in
  https://api.github.com/repos/anomalyco/opencode/releases*) file=opencode/releases.json ;;
  https://api.github.com/repos/awesome-opencode/awesome-opencode/contents/data/plugins) file=awesome/contents.json ;;
  https://models.dev/api.json) file=models/api.json ;;
  https://raw.githubusercontent.com/*) file=awesome/plugins/$(basename "$url") ;;
  https://api.github.com/repos/*) file=repos/$(echo "$url" | sed -E 's#^https://api.github.com/repos/##; s#/#__#g').json ;;
  *) exit 22 ;;
esac
cat "$FAKE_FIX/$file" || exit 22
`,
  { mode: 0o755 },
)
writeFileSync(join(fakeBin, "gh"), `#!${bash}\nexit 1\n`, { mode: 0o755 })

const all = ["alpha", "bravo", "charlie", "delta", "echo", "foxtrot", "golf", "hotel", "india", "juliet", "kilo"].map((n) => `${n}.yaml`)
const iso = (days: number) => new Date(Date.now() - days * 86_400_000).toISOString().replace(/\.\d{3}Z$/, "Z")

function sandbox(edit?: (fx: string) => void) {
  const root = mkdtempSync(join(dir, "case-"))
  const box = { home: join(root, "home"), fx: join(root, "fixtures"), log: join(root, "calls.log") }
  const cache = join(box.home, ".cache/opencode-plugin-sync")
  mkdirSync(box.home)
  cpSync(fixtures, box.fx, { recursive: true })
  mkdirSync(join(box.fx, "repos"))
  const repos = JSON.parse(readFileSync(join(fixtures, "repos.json"), "utf8"))
  for (const [slug, r] of Object.entries<any>(repos)) {
    writeRepo(box.fx, slug, r.stars, iso(r.created_days), iso(r.pushed_days))
    // the top-level listing that opencode fit is read from
    const top = (r.top as string[]).map((name) => ({ name }))
    writeFileSync(join(box.fx, "repos", `${slug.replace("/", "__")}__contents.json`), JSON.stringify(top))
  }
  edit?.(box.fx)
  return { ...box, cache, statePath: join(cache, "state.json"), noticePath: join(cache, "notice.txt"), stampPath: join(cache, "fetch.stamp") }
}

function writeRepo(fx: string, slug: string, stars: number, created: string, pushed: string) {
  writeFileSync(join(fx, "repos", `${slug.replace("/", "__")}.json`), JSON.stringify({ stargazers_count: stars, created_at: created, pushed_at: pushed }))
}

// a new plugin in the catalogue: its YAML, its listing entry and its repo metadata
function addPlugin(fx: string, name: string, stars: number, pushed = 5) {
  writeFileSync(join(fx, "awesome/plugins", `${name}.yaml`), `name: ${name}\nrepo: https://github.com/acme/${name}\ntagline: "${name} tagline"\n`)
  const contents = JSON.parse(readFileSync(join(fx, "awesome/contents.json"), "utf8"))
  contents.push({
    name: `${name}.yaml`,
    sha: `sha-${name}`,
    type: "file",
    download_url: `https://raw.githubusercontent.com/awesome-opencode/awesome-opencode/main/data/plugins/${name}.yaml`,
  })
  writeFileSync(join(fx, "awesome/contents.json"), JSON.stringify(contents))
  writeRepo(fx, `acme/${name}`, stars, iso(100), iso(pushed))
}

async function sync(box: { home: string; fx: string; log: string }, env: Record<string, string> = {}) {
  const proc = Bun.spawn([bash, script], {
    env: { HOME: box.home, PATH: fakeBin, FAKE_FIX: box.fx, FAKE_LOG: box.log, ...env },
    stdout: "ignore",
    stderr: "ignore",
  })
  return proc.exited
}

// the fetch stamp is a day old by the next run
const elapse = (box: { stampPath: string }) => rmSync(box.stampPath, { force: true })
const read = (path: string) => (existsSync(path) ? readFileSync(path, "utf8") : undefined)
const calls = (box: { log: string }) => read(box.log)?.trim().split("\n") ?? []
// the opencode fit line of a plugin entry: the entry's header, tagline, then fit
const fitOf = (text: string, name: string) => {
  const lines = text.split("\n")
  return lines[lines.findIndex((line) => line.startsWith(`- plugin ${name} (`)) + 2]
}

describe("agent-sync", () => {
  test("runs the installed scripts once per session, at most once an interval", () => {
    const runs: [string, string[]][] = []
    let clock = 0
    const start = plugin.chores((lock: string, paths: string[]) => runs.push([lock, paths]), home, () => clock)
    start("a")
    expect(runs).toEqual([[join(home, plugin.LOCK), plugin.SCRIPTS.slice(0, 2).map((script: string) => join(home, script))]])
    start("a")
    clock = plugin.INTERVAL - 1
    start("b")
    expect(runs.length).toBe(1)
    clock = plugin.INTERVAL * 2
    start("b")
    expect(runs.length).toBe(1)
    start("c")
    expect(runs.length).toBe(2)
  })

  test("one detached shell runs the scripts in turn, without blocking", async () => {
    const log = join(dir, "order")
    const lock = join(dir, "locks/run.lock")
    const first = join(dir, "first.sh")
    const second = join(dir, "second.sh")
    writeFileSync(first, `sleep 1; echo first >>${JSON.stringify(log)}\n`)
    writeFileSync(second, `echo second >>${JSON.stringify(log)}\n`)
    const before = Date.now()
    plugin.detached(lock, [first, join(dir, "missing.sh"), second])
    expect(Date.now() - before).toBeLessThan(500)
    expect(await waitFor(() => existsSync(lock))).toBe(true)
    // a second run while the first holds the lock does nothing
    plugin.detached(lock, [second])
    expect(await waitFor(() => !existsSync(lock))).toBe(true)
    expect(readFileSync(log, "utf8")).toBe("first\nsecond\n")
  })

  test("a lock older than an hour is taken over", async () => {
    const log = join(dir, "stale")
    const lock = join(dir, "stale.lock")
    mkdirSync(lock)
    const old = Date.now() / 1000 - 2 * 3600
    utimesSync(lock, old, old)
    const script = join(dir, "stale.sh")
    writeFileSync(script, `echo ran >>${JSON.stringify(log)}\n`)
    plugin.detached(lock, [script])
    expect(await waitFor(() => existsSync(log) && !existsSync(lock))).toBe(true)
  })

  test("a review notice reaches the agent once per text", () => {
    const notice = plugin.notices(home)
    expect(notice()).toBeUndefined()
    mkdirSync(join(home, plugin.NOTICE, ".."), { recursive: true })
    writeFileSync(join(home, plugin.NOTICE), "new plugin: x\n")
    expect(notice()).toBe("new plugin: x")
    expect(notice()).toBeUndefined()
    writeFileSync(join(home, plugin.NOTICE), "  \n")
    expect(notice()).toBeUndefined()
    writeFileSync(join(home, plugin.NOTICE), "new plugin: y\n")
    expect(notice()).toBe("new plugin: y")
    rmSync(join(home, plugin.NOTICE))
  })

  test("the opencode sync script is the last of the scripts", () => {
    expect(plugin.SCRIPTS.at(-1)).toBe(".config/opencode/scripts/sync-plugins.sh")
    expect(plugin.OPENCODE_NOTICE).toBe(".cache/opencode-plugin-sync/notice.txt")
  })

  test("the models script runs just before the plugin script, and its notice joins the others", () => {
    expect(plugin.SCRIPTS.at(-2)).toBe(".config/opencode/scripts/sync-models.sh")
    expect(plugin.MODELS_NOTICE).toBe(".cache/opencode-models-sync/notice.txt")
    mkdirSync(join(home, plugin.MODELS_NOTICE, ".."), { recursive: true })
    mkdirSync(join(home, plugin.OPENCODE_NOTICE, ".."), { recursive: true })
    mkdirSync(join(home, plugin.NOTICE, ".."), { recursive: true })
    const notice = plugin.notices(home)
    writeFileSync(join(home, plugin.NOTICE), "antigravity: a")
    writeFileSync(join(home, plugin.OPENCODE_NOTICE), "opencode: b")
    writeFileSync(join(home, plugin.MODELS_NOTICE), "models: c")
    expect(notice()).toBe("antigravity: a\n\nopencode: b\n\nmodels: c")
    expect(notice()).toBeUndefined()
    // a repeat of the models text alone is not shown again
    writeFileSync(join(home, plugin.MODELS_NOTICE), "models: c")
    expect(notice()).toBeUndefined()
    writeFileSync(join(home, plugin.MODELS_NOTICE), "models: d")
    expect(notice()).toBe("models: d")
    rmSync(join(home, plugin.NOTICE))
    rmSync(join(home, plugin.OPENCODE_NOTICE))
    rmSync(join(home, plugin.MODELS_NOTICE))
  })

  test("both notice files are joined, and each is deduped on its own", () => {
    mkdirSync(join(home, plugin.OPENCODE_NOTICE, ".."), { recursive: true })
    mkdirSync(join(home, plugin.NOTICE, ".."), { recursive: true })
    const notice = plugin.notices(home)
    writeFileSync(join(home, plugin.NOTICE), "antigravity: a")
    writeFileSync(join(home, plugin.OPENCODE_NOTICE), "opencode: b")
    expect(notice()).toBe("antigravity: a\n\nopencode: b")
    expect(notice()).toBeUndefined()
    // changing one file shows only that one
    writeFileSync(join(home, plugin.OPENCODE_NOTICE), "opencode: c")
    expect(notice()).toBe("opencode: c")
    rmSync(join(home, plugin.NOTICE))
    rmSync(join(home, plugin.OPENCODE_NOTICE))
  })

  test("a missing second notice file does not stop the first", () => {
    const notice = plugin.notices(home)
    rmSync(join(home, plugin.OPENCODE_NOTICE), { force: true })
    writeFileSync(join(home, plugin.NOTICE), "only antigravity")
    expect(notice()).toBe("only antigravity")
    rmSync(join(home, plugin.NOTICE))
  })

  test("registers the prompt and context hooks; context gets the notice", async () => {
    const hooks: Record<string, Function> = {}
    await plugin.default.setup({ session: { hook: async (name: string, callback: Function) => { hooks[name] = callback } } })
    expect(plugin.default.id).toBe("agent-sync")
    expect(Object.keys(hooks)).toEqual(["prompt", "context"])
    const event = { system: [] as any[] }
    hooks.context(event)
    expect(Array.isArray(event.system)).toBe(true)
  })
})

describe("opencode sync script", () => {
  test("the first run ranks the catalogue, shows the top five and records every file", async () => {
    const box = sandbox()
    await sync(box)
    const text = read(box.noticePath)!
    expect(text).toContain("Existing awesome-opencode plugins")
    for (const name of ["alpha", "bravo", "charlie", "delta", "echo"]) expect(text).toContain(`plugin ${name} (`)
    expect(text).toContain("plugin alpha (100 stars)")
    expect(text.indexOf("plugin alpha")).toBeLessThan(text.indexOf("plugin echo"))
    expect(text).not.toContain("plugin foxtrot")
    expect(text).not.toContain("plugin hotel")
    expect(text).not.toContain("plugin india")
    expect(text).not.toContain("plugin juliet")
    expect(text).not.toContain("plugin kilo")
    expect(text).toContain("tagline: Alpha does things")
    // the inventory ranks plugins only, so no release is announced
    expect(text).not.toContain("release v2.4.3")
    expect(fitOf(text, "alpha").startsWith("  opencode fit: skills only:")).toBe(true)
    expect(fitOf(text, "bravo").startsWith("  opencode fit: npm plugin:")).toBe(true)
    expect(fitOf(text, "charlie").startsWith("  opencode fit: hooks or .mcp.json:")).toBe(true)
    expect(fitOf(text, "delta")).toBe("  opencode fit: unknown: check the README")
    // echo has hooks and package.json: the npm branch wins
    expect(fitOf(text, "echo").startsWith("  opencode fit: npm plugin:")).toBe(true)
    const state = JSON.parse(read(box.statePath)!)
    expect(state.releases_seen).toEqual(["v2.4.3"])
    expect(Object.keys(state.plugins).sort()).toEqual([...all].sort())
    expect(state.plugins["alpha.yaml"]).toBe("sha-alpha")
    expect(existsSync(box.stampPath)).toBe(true)
  })

  test("the notice holds at most five entries", async () => {
    const box = sandbox()
    await sync(box)
    expect((read(box.noticePath)!.match(/^- /gm) ?? []).length).toBe(5)
  })

  test("a later run announces only the new plugin, and fetches only its metadata", async () => {
    const box = sandbox()
    await sync(box)
    addPlugin(box.fx, "lima", 90)
    elapse(box)
    rmSync(box.log, { force: true })
    await sync(box)
    const text = read(box.noticePath)!
    expect(text).toContain("New for opencode since the last check")
    expect(text).toContain("plugin lima (90 stars)")
    expect(text).not.toContain("plugin alpha")
    expect(JSON.parse(read(box.statePath)!).plugins["lima.yaml"]).toBe("sha-lima")
    expect(calls(box).some((url) => url.endsWith("/repos/acme/lima"))).toBe(true)
    expect(calls(box).some((url) => url.endsWith("/repos/acme/alpha"))).toBe(false)
  })

  test("a run with nothing new removes the notice and keeps the state", async () => {
    const box = sandbox()
    await sync(box)
    addPlugin(box.fx, "lima", 90)
    elapse(box)
    await sync(box)
    const before = JSON.parse(read(box.statePath)!)
    elapse(box)
    await sync(box)
    expect(read(box.noticePath)).toBeUndefined()
    expect(JSON.parse(read(box.statePath)!)).toEqual(before)
  })

  test("a new stable v2 release is announced once; drafts and prereleases stay quiet", async () => {
    const box = sandbox()
    await sync(box)
    const releases = JSON.parse(readFileSync(join(box.fx, "opencode/releases.json"), "utf8"))
    releases.unshift({ tag_name: "v2.4.4", name: "v2.4.4", draft: false, prerelease: false })
    writeFileSync(join(box.fx, "opencode/releases.json"), JSON.stringify(releases))
    elapse(box)
    await sync(box)
    const text = read(box.noticePath)!
    expect(text).toContain("release v2.4.4")
    expect(text).not.toContain("v2.4.3")
    expect(text).not.toContain("rc.1")
    expect(text).not.toContain("v1.19.6")
    expect(JSON.parse(read(box.statePath)!).releases_seen).toEqual(["v2.4.4", "v2.4.3"])
  })

  test("a release and new plugins arrive together, release first, capped at five", async () => {
    const box = sandbox()
    await sync(box)
    const releases = JSON.parse(readFileSync(join(box.fx, "opencode/releases.json"), "utf8"))
    releases.unshift({ tag_name: "v2.4.4", name: "v2.4.4", draft: false, prerelease: false })
    writeFileSync(join(box.fx, "opencode/releases.json"), JSON.stringify(releases))
    // five new plugins qualify; with the release that is six candidates for five places
    const newcomers = [
      ["lima", 90],
      ["mike", 85],
      ["november", 70],
      ["oscar", 65],
      ["papa", 55],
    ] as const
    for (const [name, stars] of newcomers) addPlugin(box.fx, name, stars)
    elapse(box)
    await sync(box)
    const text = read(box.noticePath)!
    expect(text.indexOf("- release v2.4.4")).toBeGreaterThanOrEqual(0)
    expect(text.indexOf("- release v2.4.4")).toBeLessThan(text.indexOf("- plugin lima ("))
    expect(text).toContain("Nix-managed; do not update it from this notice")
    expect((text.match(/^- /gm) ?? []).length).toBe(5)
    expect(text).toContain("plugin oscar (65 stars)")
    expect(text).not.toContain("plugin papa")
    // the cut plugin is still recorded, so it is not announced later
    const state = JSON.parse(read(box.statePath)!)
    expect(state.plugins["papa.yaml"]).toBe("sha-papa")
    expect(state.releases_seen).toEqual(["v2.4.4", "v2.4.3"])
  })

  test("a fetch failure keeps the previous state, notice and stamp", async () => {
    const box = sandbox()
    await sync(box)
    const state = read(box.statePath)
    const notice = read(box.noticePath)
    const old = new Date(Date.now() - 2 * 86_400_000)
    utimesSync(box.stampPath, old, old)
    const stamp = statSync(box.stampPath).mtimeMs
    await sync(box, { FAKE_CURL_FAIL: "1" })
    expect(read(box.statePath)).toBe(state)
    expect(read(box.noticePath)).toBe(notice)
    expect(statSync(box.stampPath).mtimeMs).toBe(stamp)
  })

  test("a fresh stamp skips the network", async () => {
    const box = sandbox()
    mkdirSync(box.cache, { recursive: true })
    writeFileSync(box.stampPath, "")
    await sync(box)
    expect(calls(box)).toEqual([])
    expect(existsSync(box.statePath)).toBe(false)
  })

  test("a failed metadata lookup on the first run keeps only the baseline", async () => {
    const box = sandbox((fx) => rmSync(join(fx, "repos", "acme__alpha.json")))
    await sync(box)
    expect(read(box.noticePath)).toBeUndefined()
    const state = JSON.parse(read(box.statePath)!)
    expect(Object.keys(state.plugins).length).toBe(all.length)
    expect(state.releases_seen).toEqual(["v2.4.3"])
  })

  test("a corrupt state is set aside and the run starts over as a first run", async () => {
    const box = sandbox()
    mkdirSync(box.cache, { recursive: true })
    writeFileSync(box.statePath, "{")
    expect(await sync(box)).toBe(0)
    expect(Object.keys(JSON.parse(read(box.statePath)!).plugins).length).toBe(all.length)
    expect(read(box.statePath + ".bad")).toBe("{")
    expect(read(box.noticePath)!).toContain("Existing awesome-opencode plugins")
  })

  test("a failed lookup on a later run is not recorded, so the next run retries it", async () => {
    const box = sandbox()
    await sync(box)
    addPlugin(box.fx, "lima", 90)
    rmSync(join(box.fx, "repos", "acme__lima.json"))
    elapse(box)
    await sync(box)
    expect(read(box.noticePath)).toBeUndefined()
    expect(JSON.parse(read(box.statePath)!).plugins["lima.yaml"]).toBeUndefined()
    writeFileSync(join(box.fx, "repos", "acme__lima.json"), JSON.stringify({ stargazers_count: 90, created_at: iso(100), pushed_at: iso(5) }))
    elapse(box)
    await sync(box)
    expect(read(box.noticePath)!).toContain("plugin lima (90 stars)")
  })
})

// the models.dev watch: its own cache and notice, fed by the same fake curl
const modelIds = ["deepseek-v4.1-flash", "glm-5.3", "hy4-flash", "kimi-k3.1-pro", "minimax-m3", "qwen3.8-flash"].map((id) => `opencode-go/${id}`)
function modelBox(edit?: (fx: string) => void) {
  const box = sandbox(edit)
  const cache = join(box.home, ".cache/opencode-models-sync")
  return { ...box, cache, statePath: join(cache, "models.json"), noticePath: join(cache, "notice.txt"), stampPath: join(cache, "fetch.stamp") }
}

// the models in the fixture catalogue, edited in place before the next run
function editModels(fx: string, edit: (models: Record<string, any>) => void) {
  const file = join(fx, "models/api.json")
  const doc = JSON.parse(readFileSync(file, "utf8"))
  edit(doc["opencode-go"].models)
  writeFileSync(file, JSON.stringify(doc))
}

async function syncModels(box: { home: string; fx: string; log: string }, env: Record<string, string> = {}) {
  const proc = Bun.spawn([bash, join(import.meta.dir, "../../../opencode/scripts/sync-models.sh")], {
    env: { HOME: box.home, PATH: fakeBin, FAKE_FIX: box.fx, FAKE_LOG: box.log, ...env },
    stdout: "ignore",
    stderr: "ignore",
  })
  return proc.exited
}

// the change lines of a notice; the header and the paragraph do not start with a dash
const changeRows = (text: string | undefined) => (text ?? "").split("\n").filter((line) => line.startsWith("- "))

describe("opencode models sync script", () => {
  test("the first run records the baseline and announces nothing", async () => {
    const box = modelBox()
    expect(await syncModels(box)).toBe(0)
    expect(read(box.noticePath)).toBeUndefined()
    expect(Object.keys(JSON.parse(read(box.statePath)!).models).sort()).toEqual(modelIds)
    expect(existsSync(box.stampPath)).toBe(true)
  })

  test("a new model is announced as one new line", async () => {
    const box = modelBox()
    await syncModels(box)
    editModels(box.fx, (models) => {
      models["mimo-v2.6-flash"] = { id: "mimo-v2.6-flash", name: "MiMo V2.6 Flash", limit: { context: 262144, output: 65536 }, cost: { input: 0.1, output: 0.2, cache_read: 0.01 } }
    })
    elapse(box)
    await syncModels(box)
    expect(changeRows(read(box.noticePath))).toEqual(["- new: opencode-go/mimo-v2.6-flash listed"])
  })

  test("only the assigned openrouter models are watched", async () => {
    const box = modelBox()
    await syncModels(box)
    const file = join(box.fx, "models/api.json")
    const doc = JSON.parse(readFileSync(file, "utf8"))
    const model = { limit: { context: 1048576, output: 131072 }, cost: { input: 0.04, output: 0.08, cache_read: 0.03 } }
    doc.openrouter = { models: { "z-ai/glm-5.3-flash": model, "z-ai/glm-5.3": model } }
    writeFileSync(file, JSON.stringify(doc))
    elapse(box)
    await syncModels(box)
    expect(changeRows(read(box.noticePath))).toEqual(["- new: openrouter/z-ai/glm-5.3-flash listed"])
  })

  test("a price change is announced as price", async () => {
    const box = modelBox()
    await syncModels(box)
    editModels(box.fx, (models) => (models["glm-5.3"].cost.input = 0.7))
    elapse(box)
    await syncModels(box)
    expect(changeRows(read(box.noticePath))).toEqual(["- price: opencode-go/glm-5.3 input 0.6->0.7, output 2.2->2.2, cache_read 0.11->0.11"])
  })

  test("a context change is announced as context", async () => {
    const box = modelBox()
    await syncModels(box)
    editModels(box.fx, (models) => (models["glm-5.3"].limit.context = 300000))
    elapse(box)
    await syncModels(box)
    expect(changeRows(read(box.noticePath))).toEqual(["- context: opencode-go/glm-5.3 context 200000->300000, output 131072->131072"])
  })

  test("a status change is announced as status", async () => {
    const box = modelBox()
    await syncModels(box)
    editModels(box.fx, (models) => (models["minimax-m3"].status = "deprecated"))
    elapse(box)
    await syncModels(box)
    expect(changeRows(read(box.noticePath))).toEqual(["- status: opencode-go/minimax-m3 status active->deprecated"])
  })

  test("a corrupt state is set aside and the run starts over as a first run", async () => {
    const box = modelBox()
    mkdirSync(box.cache, { recursive: true })
    writeFileSync(box.statePath, "{")
    expect(await syncModels(box)).toBe(0)
    expect(Object.keys(JSON.parse(read(box.statePath)!).models).sort()).toEqual(modelIds)
    expect(read(box.statePath + ".bad")).toBe("{")
    expect(read(box.noticePath)).toBeUndefined()
  })

  test("the notice names the assignment files and asks for approval", async () => {
    const box = modelBox()
    await syncModels(box)
    editModels(box.fx, (models) => (models["glm-5.3"].cost.input = 0.7))
    elapse(box)
    await syncModels(box)
    const text = read(box.noticePath)!
    expect(text).toContain("opencode.jsonc")
    expect(text).toContain("exploreModel")
    expect(text).toContain("wait for approval")
  })

  test("a model that disappears is announced as removed", async () => {
    const box = modelBox()
    await syncModels(box)
    editModels(box.fx, (models) => delete models["qwen3.8-flash"])
    elapse(box)
    await syncModels(box)
    expect(changeRows(read(box.noticePath))).toEqual(["- removed: opencode-go/qwen3.8-flash no longer listed"])
    expect(Object.keys(JSON.parse(read(box.statePath)!).models)).not.toContain("opencode-go/qwen3.8-flash")
  })

  test("a run with no change removes the notice and keeps the state", async () => {
    const box = modelBox()
    await syncModels(box)
    editModels(box.fx, (models) => (models["glm-5.3"].cost.input = 0.7))
    elapse(box)
    await syncModels(box)
    const before = JSON.parse(read(box.statePath)!)
    elapse(box)
    await syncModels(box)
    expect(read(box.noticePath)).toBeUndefined()
    expect(JSON.parse(read(box.statePath)!)).toEqual(before)
  })

  test("a failed fetch keeps the previous state, notice and stamp", async () => {
    const box = modelBox()
    await syncModels(box)
    editModels(box.fx, (models) => (models["glm-5.3"].cost.input = 0.7))
    elapse(box)
    await syncModels(box)
    const state = read(box.statePath)
    const notice = read(box.noticePath)
    expect(notice).toBeDefined()
    editModels(box.fx, (models) => (models["glm-5.3"].cost.input = 0.9))
    const old = new Date(Date.now() - 2 * 86_400_000)
    utimesSync(box.stampPath, old, old)
    const stamp = statSync(box.stampPath).mtimeMs
    await syncModels(box, { FAKE_CURL_FAIL: "1" })
    expect(read(box.statePath)).toBe(state)
    expect(read(box.noticePath)).toBe(notice)
    expect(statSync(box.stampPath).mtimeMs).toBe(stamp)
  })

  test("a fresh stamp skips the network", async () => {
    const box = modelBox()
    mkdirSync(box.cache, { recursive: true })
    writeFileSync(box.stampPath, "")
    await syncModels(box)
    expect(calls(box)).toEqual([])
    expect(existsSync(box.statePath)).toBe(false)
  })
})
