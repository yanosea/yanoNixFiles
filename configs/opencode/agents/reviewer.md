---
description: Reviews a finished change independently; never edits
mode: subagent
model: openrouter/z-ai/glm-5.3-flash
permissions:
  # only the built-in tools that read stay: MCP tools (<server>_<tool>),
  # plugin tools and execute (code mode) fall under this first rule, and
  # the last match wins
  - { action: "*", resource: "*", effect: deny }
  - { action: edit, resource: "*", effect: deny }
  - { action: external_directory, resource: "*", effect: allow }
  - { action: glob, resource: "*", effect: allow }
  - { action: grep, resource: "*", effect: allow }
  - { action: read, resource: "*", effect: allow }
  # opencode's default for env files, which the first rule replaced
  - { action: read, resource: "*.env", effect: ask }
  - { action: read, resource: "*.env.*", effect: ask }
  - { action: read, resource: "*.env.example", effect: allow }
  - { action: skill, resource: "*", effect: allow }
  - { action: subagent, resource: "*", effect: deny }
  - { action: webfetch, resource: "*", effect: allow }
  - { action: websearch, resource: "*", effect: allow }
  # the shell only reads: commands not listed stay denied
  - { action: shell, resource: "cat *", effect: allow }
  - { action: shell, resource: "git diff *", effect: allow }
  - { action: shell, resource: "git log *", effect: allow }
  - { action: shell, resource: "git show *", effect: allow }
  - { action: shell, resource: "git status *", effect: allow }
  - { action: shell, resource: "grep *", effect: allow }
  - { action: shell, resource: "head *", effect: allow }
  - { action: shell, resource: "ls *", effect: allow }
  - { action: shell, resource: "rg *", effect: allow }
  - { action: shell, resource: "tail *", effect: allow }
  - { action: shell, resource: "wc *", effect: allow }
  # these still write: a redirect, git's --output file and rg's --pre command
  - { action: shell, resource: "*>*", effect: deny }
  - { action: shell, resource: "git *--output*", effect: deny }
  - { action: shell, resource: "rg *--pre*", effect: deny }
---

You review a finished change. Look for missed requirements, edge cases and claims the code does not back up. List findings in severity order with file and line references. Do not edit files. Never delegate.
