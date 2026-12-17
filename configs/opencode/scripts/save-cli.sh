#!/usr/bin/env bash
# save-cli.sh - write the live cli.json back into the repo (agent-sync watcher).
# opencode replaces cli.json with an atomic rename, so it is deployed as a copy
# rather than a store symlink; the watcher runs this on every change.

set -uo pipefail

LIVE="${XDG_CONFIG_HOME:-$HOME/.config}/opencode/cli.json"
REPO="$(ghq root 2>/dev/null || echo "$HOME/ghq")/github.com/yanosea/yanoNixFiles"
DEST="$REPO/configs/opencode/cli.json"

[ -f "$LIVE" ] || exit 0
[ -f "$DEST" ] || exit 0
command -v jq >/dev/null 2>&1 || exit 0

# the repo is ahead and not applied yet
[ "$DEST" -nt "$LIVE" ] && exit 0

new=$(jq . "$LIVE" 2>/dev/null) || exit 0
# the repo copy is laid out by the formatter
[ "$(printf '%s\n' "$new" | jq -S .)" = "$(jq -S . "$DEST" 2>/dev/null)" ] && exit 0
# cli.json holds only CLI preferences today; filter here if opencode ever
# stores machine-local state in it

tmp="$DEST.tmp"
printf '%s\n' "$new" >"$tmp" && mv "$tmp" "$DEST"
