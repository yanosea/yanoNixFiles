#
# application-specific environment settings
#

# google drive
: "${GOOGLE_DRIVE:=$HOME/google_drive}"
# starship prompt
: "${STARSHIP_CONFIG:=$XDG_CONFIG_HOME/starship/starship.toml}"
# wakatime
: "${WAKATIME_HOME:=$XDG_CONFIG_HOME/wakatime}"
# yazi file manager
: "${YAZI_CONFIG_HOME:=$XDG_CONFIG_HOME/yazi-alt}"
# per-directory-history
: "${HISTORY_BASE:=$XDG_STATE_HOME/zsh/per-directory-history}"
PER_DIRECTORY_HISTORY_TOGGLE=^Xj
# claude ai
: "${CLAUDE_CONFIG_DIR:=$XDG_CONFIG_HOME/claude}"
# openai codex
: "${CODEX_HOME:=$XDG_CONFIG_HOME/codex}"
# xai grok build
: "${GROK_HOME:=$XDG_CONFIG_HOME/grok}"
# google antigravity / gemini
: "${ANTIGRAVITY_APP_DATA_DIR:=$HOME/.gemini/antigravity-cli}"
: "${ANTIGRAVITY_CONFIG_DIR:=$HOME/.gemini/config}"
export GOOGLE_DRIVE STARSHIP_CONFIG WAKATIME_HOME YAZI_CONFIG_HOME
export HISTORY_BASE PER_DIRECTORY_HISTORY_TOGGLE
export CLAUDE_CONFIG_DIR CODEX_HOME GROK_HOME ANTIGRAVITY_APP_DATA_DIR ANTIGRAVITY_CONFIG_DIR
