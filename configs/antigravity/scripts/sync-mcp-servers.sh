#!/usr/bin/env bash
# sync-mcp-servers.sh - reconcile agy MCP servers with configs/agents/mcp-servers.conf,
# which configs/default.nix writes out as ~/.agents/mcp-servers.json.
# Run from the opencode agent-sync plugin: agy skips its own hooks once ~30
# plugins are loaded. mcp_config.json is rewritten directly rather than through
# `agy mcp add`, whose argument splitting drops http urls.

set -uo pipefail

MCP_SERVERS_JSON="${HOME}/.agents/mcp-servers.json"
MCP_CONFIG="${HOME}/.gemini/config/mcp_config.json"

[ ! -f "$MCP_SERVERS_JSON" ] && exit 0
command -v jq >/dev/null 2>&1 || exit 0

current='{}'
[ -s "$MCP_CONFIG" ] && current=$(cat "$MCP_CONFIG")

# the declared servers antigravity gets replace the whole server map, so
# undeclared ones go away; the rest of the file is kept
updated=$(jq -c --slurpfile declared "$MCP_SERVERS_JSON" '
  .mcpServers = ($declared[0]
    | with_entries(select(.value.skip | index("antigravity") | not))
    | map_values(
        if .transport == "stdio" then
          {command: .command[0], args: .command[1:]} + (if .env == {} then {} else {env} end)
        else {serverUrl: .url} end))
' <<<"$current") || exit 0

[ "$updated" = "$(jq -c . <<<"$current")" ] && exit 0
mkdir -p "$(dirname "$MCP_CONFIG")"
jq . <<<"$updated" >"$MCP_CONFIG.tmp" && mv "$MCP_CONFIG.tmp" "$MCP_CONFIG"

exit 0
