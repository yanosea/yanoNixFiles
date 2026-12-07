#
# credentials settings (sops-managed)
#

# anthropic api
export ANTHROPIC_API_KEY=$(cat $XDG_DATA_HOME/sops/ANTHROPIC_API_KEY 2>/dev/null || echo "")
# firecrawl api
export FIRECRAWL_API_KEY=$(cat $XDG_DATA_HOME/sops/FIRECRAWL_API_KEY 2>/dev/null || echo "")
# openai api
export OPENAI_API_KEY=$(cat $XDG_DATA_HOME/sops/OPENAI_API_KEY 2>/dev/null || echo "")
# openclaw gateway (the cli needs the same token the gateway is started with,
# and sops-nix decrypts onto a ram disk, so fall back to the gateway's own copy)
export OPENCLAW_GATEWAY_TOKEN=$(cat $XDG_DATA_HOME/sops/OPENCLAW_GATEWAY_TOKEN 2>/dev/null || cat $XDG_STATE_HOME/openclaw/secrets/OPENCLAW_GATEWAY_TOKEN 2>/dev/null || echo "")
# opencode console personal key (calls models as me, so go's allowance applies)
export OPENCODE_API_KEY=$(cat $XDG_DATA_HOME/sops/OPENCODE_API_KEY 2>/dev/null || echo "")
# openrouter: deepseek and glm, then the premium agents' key with its own cap.
# the management key stays a file, read only when an agent checks the account
export OPENROUTER_API_KEY=$(cat $XDG_DATA_HOME/sops/OPENROUTER_API_KEY 2>/dev/null || echo "")
export OPENROUTER_PREMIUM_API_KEY=$(cat $XDG_DATA_HOME/sops/OPENROUTER_PREMIUM_API_KEY 2>/dev/null || echo "")
# spotify api
export SPOTIFY_ID=$(cat $XDG_DATA_HOME/sops/SPOTIFY_ID 2>/dev/null || echo "")
export SPOTIFY_REDIRECT_URI=$(cat $XDG_DATA_HOME/sops/SPOTIFY_REDIRECT_URI 2>/dev/null || echo "")
export SPOTIFY_REFRESH_TOKEN=$(cat $XDG_DATA_HOME/sops/SPOTIFY_REFRESH_TOKEN 2>/dev/null || echo "")
export SPOTIFY_SECRET=$(cat $XDG_DATA_HOME/sops/SPOTIFY_SECRET 2>/dev/null || echo "")
# tavily api
export TAVILY_API_KEY=$(cat $XDG_DATA_HOME/sops/TAVILY_API_KEY 2>/dev/null || echo "")
# trello api
export TRELLO_KEY=$(cat $XDG_DATA_HOME/sops/TRELLO_KEY 2>/dev/null || echo "")
export TRELLO_TOKEN=$(cat $XDG_DATA_HOME/sops/TRELLO_TOKEN 2>/dev/null || echo "")
export TRELLO_USER=$(cat $XDG_DATA_HOME/sops/TRELLO_USER 2>/dev/null || echo "")

