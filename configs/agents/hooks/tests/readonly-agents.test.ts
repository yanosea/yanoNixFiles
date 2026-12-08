import { describe, expect, test } from "bun:test"
import { readdirSync, readFileSync } from "node:fs"
import { join } from "node:path"

type Rule = { action: string; resource: string; effect: "allow" | "ask" | "deny" }
const root = join(import.meta.dir, "../../../opencode")
const global: Rule[] = Bun.JSONC.parse(readFileSync(join(root, "opencode.jsonc"), "utf8")).permissions
const agents = Object.fromEntries(readdirSync(join(root, "agents")).map((file) => {
  const front = readFileSync(join(root, "agents", file), "utf8").split(/^---$/m)[1]
  return [file.replace(/\.md$/, ""), (Bun.YAML.parse(front) as { permissions?: Rule[] }).permissions ?? []]
}))

// opencode 2.4.5's wildcard match and rule order: agent rules follow the
// global ones, the action is matched like the resource, the last match wins,
// no match asks, and any denied subcommand denies the whole command.
function matches(value: string, pattern: string) {
  let source = pattern.replaceAll("\\", "/").replace(/[.+^${}()|[\]\\]/g, "\\$&").replace(/\*/g, ".*").replace(/\?/g, ".")
  if (source.endsWith(" .*")) source = source.slice(0, -3) + "( .*)?"
  return new RegExp(`^${source}$`, "s").test(value.replaceAll("\\", "/"))
}
function decide(agent: string, action: string, ...resources: string[]) {
  const rules = [...global, ...agents[agent]].filter((rule) => matches(action, rule.action))
  const effects = resources.map((resource) => rules.findLast((rule) => matches(resource, rule.resource))?.effect ?? "ask")
  return effects.includes("deny") ? "deny" : effects.includes("ask") ? "ask" : "allow"
}
const shell = (agent: string, ...commands: string[]) => decide(agent, "shell", ...commands)

const readOnly = Object.keys(agents).filter((agent) => agents[agent].some((rule) => rule.action === "edit" && rule.resource === "*" && rule.effect === "deny"))

describe("read-only OpenCode agents", () => {
  test("cover every agent that denies edits", () => {
    expect(readOnly.sort()).toEqual(["explore", "planner", "premium-fable-architect", "premium-opus", "reviewer", "smart"])
  })
  test.each(readOnly)("%s cannot change state through the shell", (agent) => {
    for (const command of [
      "git add .", "git checkout main", "git commit -m fix", "git merge topic", "git push", "git rebase main",
      "git reset --hard", "git restore file", "git stash", "git diff --output=patch", "git log --output=log",
      "cat a > b", "echo x >> file", "git diff > patch", "sed -i s/a/b/ file", "tee file", "rm file",
      "python3 -c 'open(\"f\", \"w\")'", "rg --pre sh pattern", "opencode api post /session",
    ]) expect([command, shell(agent, command)]).toEqual([command, "deny"])
    // the scanner checks each piped or chained command on its own
    expect(shell(agent, "git diff", "tee patch")).toBe("deny")
    expect(shell(agent, "git status", "git commit -m fix")).toBe("deny")
  })
  test.each(readOnly)("%s keeps the read-only commands", (agent) => {
    for (const command of [
      "cat file", "git diff", "git diff HEAD~1 -- file", "git log --oneline -5", "git show HEAD", "git status",
      "git status --short", "grep -n word file", "head -5 file", "ls", "rg pattern", "tail file", "wc -l file",
    ]) expect([command, shell(agent, command)]).toEqual([command, "allow"])
  })
  test.each(readOnly)("%s cannot call MCP tools, plugin tools or execute", (agent) => {
    // MCP tools are <server>_<tool>; a plugin tool's action is its own name
    for (const action of ["execute", "files_write_file", "generate_image", "machine_forward",
      "opencode_list_mcp_resources", "opencode_read_mcp_resource", "plugin_tool", "todowrite"]) {
      expect([action, decide(agent, action, "*")]).toEqual([action, "deny"])
    }
  })
  test.each(readOnly)("%s keeps the built-in read tools", (agent) => {
    for (const action of ["external_directory", "glob", "grep", "read", "skill", "webfetch", "websearch"]) {
      expect([action, decide(agent, action, "src/main.ts")]).toEqual([action, "allow"])
    }
    expect(decide(agent, "read", "app/.env")).toBe("ask")
    expect(decide(agent, "read", "app/.env.example")).toBe("allow")
  })
  test("leaves the shell to agents that write", () => {
    for (const agent of ["manager", "premium-opus-heavy", "worker"]) expect(shell(agent, "git commit -m fix")).toBe("allow")
  })
})
