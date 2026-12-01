# shellcheck shell=bash
# agent-memory-peers: register the syncthing peers and the agent-memory folder
# over the rest api, since the device ids come from sops and exist only at run
# time. env: SYNCTHING_CONFIG_DIR, MEMORY_DIR, PEER_ID_FILES (`<name>=<path>`
# per line), SELF_ID_FILE (may be empty), SYNCTHING_API (host:port)
set -euo pipefail

api="http://${SYNCTHING_API:-127.0.0.1:8384}/rest"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# syncthing and sops-nix may still be starting
for ((i = 0; ; i++)); do
  key=$(xmllint --xpath 'string(configuration/gui/apikey)' "$SYNCTHING_CONFIG_DIR/config.xml" 2>/dev/null || true)
  if [ -n "$key" ]; then
    printf 'X-API-Key: %s' "$key" >"$tmp/headers"
    curl -sf -H "@$tmp/headers" "$api/system/status" >"$tmp/status" && break
  fi
  if [ "$i" -ge 120 ]; then
    echo "syncthing api did not answer" >&2
    exit 1
  fi
  sleep 1
done

call() { curl -sSf -H "@$tmp/headers" "$@"; }
me=$(jq -r .myID "$tmp/status")

if [ -n "${SELF_ID_FILE:-}" ] && [ -r "$SELF_ID_FILE" ] && [ "$(cat "$SELF_ID_FILE")" != "$me" ]; then
  echo "warning: this host's device id differs from the one in sops" >&2
fi

# every peer must be readable before anything is removed
echo '[]' >"$tmp/peers"
while IFS='=' read -r name path; do
  [ -n "$name" ] || continue
  for ((i = 0; ; i++)); do
    if [ -r "$path" ]; then
      break
    fi
    if [ "$i" -ge 60 ]; then
      echo "cannot read the device id of $name" >&2
      exit 1
    fi
    sleep 1
  done
  jq --arg name "$name" --rawfile id "$path" \
    '. + [{deviceID: ($id | gsub("\\s"; "")), name: $name}]' "$tmp/peers" >"$tmp/next"
  mv "$tmp/next" "$tmp/peers"
done <<<"${PEER_ID_FILES:-}"

jq -c '.[]' "$tmp/peers" >"$tmp/devices"
while IFS= read -r device; do
  call --json "$device" "$api/config/devices" >/dev/null
done <"$tmp/devices"

jq -n --arg me "$me" --arg path "$MEMORY_DIR" --slurpfile peers "$tmp/peers" '{
  id: "agent-memory", label: "agent-memory", path: $path, type: "sendreceive",
  devices: ([{deviceID: $me}] + [$peers[0][] | {deviceID}])
}' >"$tmp/folder"
call --json "@$tmp/folder" "$api/config/folders" >/dev/null

# devices that are no longer declared
call "$api/config/devices" >"$tmp/known"
jq -r --arg me "$me" --slurpfile peers "$tmp/peers" \
  '[.[].deviceID] - [$me] - [$peers[0][].deviceID] | .[]' "$tmp/known" >"$tmp/stale"
while IFS= read -r stale; do
  call -X DELETE "$api/config/devices/$stale" >/dev/null
done <"$tmp/stale"

echo "agent-memory shared with $(jq length "$tmp/peers") peers"
