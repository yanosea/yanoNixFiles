#!/usr/bin/env bash
# save-quota-settings.sh - write the live opencode-quota settings back into the
# repo (agent-sync watcher). The plugin replaces settings.jsonc with an atomic
# rename, so it is deployed as a copy rather than a store symlink.

set -uo pipefail

LIVE="${XDG_CONFIG_HOME:-$HOME/.config}/opencode/opencode-quota/settings.jsonc"
REPO="$(ghq root 2>/dev/null || echo "$HOME/ghq")/github.com/yanosea/yanoNixFiles"
DEST="$REPO/configs/opencode/opencode-quota/settings.jsonc"

[ -f "$LIVE" ] || exit 0
[ -f "$DEST" ] || exit 0

# the repo is ahead and not applied yet
[ "$DEST" -nt "$LIVE" ] && exit 0
cmp -s "$LIVE" "$DEST" && exit 0

tmp="$DEST.tmp"
cp "$LIVE" "$tmp" && mv "$tmp" "$DEST"
