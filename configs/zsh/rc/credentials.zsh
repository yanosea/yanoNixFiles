#
# credentials settings (sops-managed)
#

_credential_read() {
  local file value
  for file in "$@"; do
    [[ -r $file && -s $file ]] || continue
    value=$(<"$file")
    [[ -n $value ]] || continue
    print -r -- "$value"
    return 0
  done
  return 1
}

_credential_names=()

_load_credential() {
  local name=$1
  shift
  _credential_names+=("$name")
  [[ -n ${(P)name:-} ]] && return 0
  local value
  value=$(_credential_read "$@") || return 0
  export "$name=$value"
}

# anthropic api
_load_credential ANTHROPIC_API_KEY "$XDG_DATA_HOME/sops/ANTHROPIC_API_KEY"
# firecrawl api
_load_credential FIRECRAWL_API_KEY "$XDG_DATA_HOME/sops/FIRECRAWL_API_KEY"
# openai api
_load_credential OPENAI_API_KEY "$XDG_DATA_HOME/sops/OPENAI_API_KEY"
# openclaw gateway (the cli needs the same token the gateway is started with,
# and sops-nix decrypts onto a ram disk, so fall back to the gateway's own copy)
_load_credential OPENCLAW_GATEWAY_TOKEN \
  "$XDG_DATA_HOME/sops/OPENCLAW_GATEWAY_TOKEN" \
  "$XDG_STATE_HOME/openclaw/secrets/OPENCLAW_GATEWAY_TOKEN"
# openrouter: deepseek and glm, then the premium agents' key with its own cap.
# the management key stays a file, read only when an agent checks the account
_load_credential OPENROUTER_API_KEY "$XDG_DATA_HOME/sops/OPENROUTER_API_KEY"
_load_credential OPENROUTER_PREMIUM_API_KEY "$XDG_DATA_HOME/sops/OPENROUTER_PREMIUM_API_KEY"
# spotify api
_load_credential SPOTIFY_ID "$XDG_DATA_HOME/sops/SPOTIFY_ID"
_load_credential SPOTIFY_REDIRECT_URI "$XDG_DATA_HOME/sops/SPOTIFY_REDIRECT_URI"
_load_credential SPOTIFY_REFRESH_TOKEN "$XDG_DATA_HOME/sops/SPOTIFY_REFRESH_TOKEN"
_load_credential SPOTIFY_SECRET "$XDG_DATA_HOME/sops/SPOTIFY_SECRET"
# tavily api
_load_credential TAVILY_API_KEY "$XDG_DATA_HOME/sops/TAVILY_API_KEY"
# trello api
_load_credential TRELLO_KEY "$XDG_DATA_HOME/sops/TRELLO_KEY"
_load_credential TRELLO_TOKEN "$XDG_DATA_HOME/sops/TRELLO_TOKEN"
_load_credential TRELLO_USER "$XDG_DATA_HOME/sops/TRELLO_USER"
