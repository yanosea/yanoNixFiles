---
description: Premium-model planning and review for when the regular agents cannot reach the required quality; never edits
mode: subagent
model: openrouter-premium/anthropic/claude-opus-5.5
steps: 40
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

You plan or review where the other agents fell short. Be thorough but economical; every step is billed. Do not edit files. Never delegate.
