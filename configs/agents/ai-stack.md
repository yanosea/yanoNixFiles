# AI stack

Change this file in the same commit as the setting it describes. Where it disagrees with the files named last, the files win.

- Billing: dsh, openclaw and opencode run on OpenRouter pay-as-you-go. Grok, in openclaw and `grok-build`, runs on SuperGrok Lite (OAuth).
- Keys: `OPENROUTER_API_KEY` (normal) and `OPENROUTER_PREMIUM_API_KEY` (premium), each capped at $100 a month; the workspace budget caps both together at $100 a month. Only the `premium-*` agents use the premium key, each behind an approval.
- Models on the normal key: DeepSeek V4.1 Flash 1214 (Pareto Inference, no ZDR) for manager, planner, smart, worker, explore and title; GLM 5.3 Flash (Fireworks flex, no ZDR) for reviewer; Haiku 5.5 (Bedrock, ZDR) is allowed with no role. opencode and openclaw pin these providers; dsh cannot pin providers or request flex, so the guardrail's provider allowlist (Pareto Inference, Fireworks, Bedrock) and default routing decide for it, with Fireworks on its standard lane.
- Models on the premium key: Fable 5.2 (Anthropic, no ZDR, kept up to 30 days) for `premium-fable-architect`; Opus 5.5 (Bedrock or Vertex, ZDR) for `premium-opus` and `premium-opus-heavy`.
- Reasoning effort in dsh, openclaw and opencode: each harness applies its own default, which can differ from the model's. The only setting is openclaw's premium guard, which gives a premium child `high` unless the spawn names a level: the child would otherwise inherit the caller's, and Opus and Fable reject disabled thinking. Add one only where a model needs it, and say why beside the setting.
- Web search: opencode uses Tavily, then Firecrawl; openclaw uses `parallel-free`, which needs no key and no bill; dsh has no `web_search`, because its search needs a DeepSeek key, so it searches with the keyless Exa MCP and reads pages with `web_fetch`.
- Files that hold the settings: `configs/agents/hooks/bridges/openclaw-premium-guard/index.ts`, `configs/agents/mcp-servers.conf`, `configs/dsh/cordis.patch.yml`, `configs/opencode/agents/`, `configs/opencode/instructions/websearch.md`, `configs/opencode/opencode.jsonc`, `lib/ai-models.nix`, `outputs/home-manager/hosts/yanoMac/cli/openclaw.nix`.
