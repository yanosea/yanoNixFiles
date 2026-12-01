# claude model tiers, most capable first
let
  # the aliases claude code ships (`opus`, `sonnet`) already follow the newest
  # release of each tier, but `ANTHROPIC_DEFAULT_*_MODEL` rejects an alias and
  # takes a full id only, so the current id of each tier is pinned here.
  # check-model-drift.sh reports at session start when a tier has a newer one.
  # fable is left out: on pro it can bill to usage credits instead of the plan
  tiers = [
    {
      name = "opus";
      id = "claude-opus-5-5";
    }
    {
      name = "sonnet";
      id = "claude-sonnet-5-5";
    }
  ];
in
{
  # plan mode runs on the top tier; leaving a whole session there is what burns
  # its share, so execution and subagents drop to the next one
  plan = (builtins.head tiers).id;
  run = (builtins.elemAt tiers 1).id;
}
