#!/usr/bin/env bash
# sync-mcp-servers.sh - Reconcile the user-scope MCP servers with the set
# declared in configs/agents/mcp-servers.conf (SessionStart, async).
#
# The conf file is authoritative: configs/default.nix writes it out as
# ~/.agents/mcp-servers.json, and here missing or changed servers are
# (re-)added and undeclared ones are removed. User-scope MCP lives only in
# .claude.json, which Claude Code rewrites at runtime and Nix cannot manage, so
# this hook is what keeps it declarative. Use the project scope (`-s local`) for
# one-off servers; plugin-provided ones are not user-scope and are never touched.

set -uo pipefail

# keep any claude call on the subscription login; the sops api key would bill per token
unset ANTHROPIC_API_KEY

MCP_SERVERS_JSON="${HOME}/.agents/mcp-servers.json"
CLAUDE_JSON="${CLAUDE_CONFIG_DIR:-$HOME}/.claude.json"

[ ! -f "$MCP_SERVERS_JSON" ] && exit 0
command -v jq >/dev/null 2>&1 || exit 0

# the declared servers claude gets, in .claude.json's own shape
desired=$(jq -c '
  with_entries(select(.value.skip | index("claude") | not))
  | map_values(
      if .transport == "stdio" then
        {type: "stdio", command: .command[0], args: .command[1:], env: .env}
      else {type: .transport, url: .url} end)
' "$MCP_SERVERS_JSON") || exit 0

current='{}'
[ -f "$CLAUDE_JSON" ] && current=$(jq -c '.mcpServers // {}' "$CLAUDE_JSON" 2>/dev/null || echo '{}')

# --- add: declared but missing, or registered with other settings ------------
while IFS= read -r name; do
  [ -z "$name" ] && continue
  want=$(jq -c --arg n "$name" '.[$n]' <<<"$desired")
  have=$(jq -c --arg n "$name" '.[$n] // {} | if .type == "stdio" or .command then
      {type: "stdio", command, args: (.args // []), env: (.env // {})}
    else {type, url} end' <<<"$current")
  [ "$want" = "$have" ] && continue
  claude mcp remove "$name" --scope user >/dev/null 2>&1 || true
  claude mcp add-json "$name" "$want" --scope user >/dev/null 2>&1 || true
done < <(jq -r 'keys[]' <<<"$desired")

# --- remove: registered in user scope but not declared -----------------------
# .claude.json rather than `claude mcp list`, which mixes in plugin/project
# servers and health-checks every one.
while IFS= read -r name; do
  [ -z "$name" ] && continue
  jq -e --arg n "$name" 'has($n)' <<<"$desired" >/dev/null && continue
  claude mcp remove "$name" --scope user >/dev/null 2>&1 || true
done < <(jq -r 'keys[]' <<<"$current")

exit 0
