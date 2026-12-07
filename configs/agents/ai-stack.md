# AI stack

Change this file in the same commit as the setting it describes. Where it disagrees with the files named last, the files win.

- Billing: AI runs on OpenRouter pay-as-you-go. SuperGrok Lite stays for Grok (OAuth).
- Harnesses in use: dsh, openclaw, opencode.
- Keys: `OPENROUTER_API_KEY` (normal, $80 a month) and `OPENROUTER_PREMIUM_API_KEY` (premium, $20 a month). Only the `premium-*` agents use the premium key, each behind an approval.
- Models on the normal key: DeepSeek V4.1 Flash 1017 (Cohere or Sail, ZDR) for manager, planner, smart, worker, explore and title; GLM 5.3 Flash (Pareto, ZDR) for reviewer; Haiku 5.5 (Bedrock, ZDR) is allowed with no role.
- Models on the premium key: Fable 5.2 (Anthropic, no ZDR, kept up to 30 days) for `premium-fable-architect`; Opus 5.5 (Bedrock or Vertex, ZDR) for `premium-opus` and `premium-opus-heavy`.
- Reasoning effort stays at each model's default. Set it only where a model clearly needs it lowered, and say why beside the setting.
- Web search order: Tavily, then Firecrawl.
- Files that hold the settings: `configs/dsh/cordis.patch.yml`, `configs/opencode/agents/`, `configs/opencode/opencode.jsonc`, `outputs/home-manager/hosts/yanoMac/cli/openclaw.nix`.
