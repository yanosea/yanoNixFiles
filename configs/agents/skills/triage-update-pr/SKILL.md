---
name: triage-update-pr
description: Triage a failing daily flake.lock auto-update PR (branch auto-update/flake-lock/<date>) - find the failing job, identify the root cause, check upstream nixpkgs, then comment in English and close or merge. Use when the user says today's auto-update PR or its CI failed.
---

# Triage the flake.lock auto-update PR

## 1. Find the PR and the runs that count

```bash
gh pr list --state open --json number,title,headRefName,createdAt
# with a number from the list, or the one the user named:
gh pr view <n> --json state,mergedAt
gh pr checks <n>
gh run list --branch auto-update/flake-lock/<date> --json databaseId,name,status,conclusion,event
```

- `state` is `OPEN`, `CLOSED`, or `MERGED`, and it decides what you may advise. Read it first: `gh pr checks` and `gh run view` also answer for closed PRs and deleted branches, so a `pending` check does not mean the PR is alive. A closed PR may have no branch left, and cannot be merged.
- The updater opens the PR with a GitHub App token, so the PR's own `pull_request` runs are the real ones. `Auto Approve Owner's PR` is expected to be `skipped` there, because the author is the app, not the owner.
- `Auto Merge Dependency PR` runs on `workflow_run` and is listed under `main`, not the branch. If all three test workflows passed and only that one failed, it is the 10800 s (3 h) wait timing out, not a breakage: say so and offer `gh pr merge <n> --merge` (only while the state is `OPEN`).

## 2. Extract the error

```bash
gh run view <run-id> --json jobs --jq '.jobs[]|"\(.name) \(.conclusion)"'
gh run view <run-id> --log-failed | sed 's/.*UNKNOWN STEP\t[^ ]* //' | grep -E -A8 'Cannot build|Failed tests|error:'
```

- Note the failing derivation name and its `/nix/store/<hash>-...drv` path.
- Check whether every host fails on the same derivation.
- If the failure looks transient (a cache or network error), rerun it and stay attached: `gh run rerun <id> --failed`, then watch it in the background with `gh run watch <id> --compact -i 30 --exit-status` and report the conclusion and any new failure. Do not reply `pending` and stop.

## 3. Decide whether it is upstream

- Read memory `ci-quality-backlog` and `ci-failure-triage-policy` before proposing any fix.
- Search upstream:

```bash
gh search issues --repo NixOS/nixpkgs "<package or failing test>" --json number,title,state,url
gh search prs --repo NixOS/nixpkgs "<package>" --json number,title,state,url
```

- If Hydra fails on the same `.drv` hash, the failure is upstream and there is no cached binary.
- For a merged fix, compare its merge time with the pinned `nixpkgs` rev from `gh pr diff <n>`. If the fix is newer than the rev, it has not reached the channel yet.
- Upstream breakage is never patched locally (no overlays, no pins). Wait for a later auto-update.

## 4. Comment and close

Write the comment in English to a scratchpad file and pass it with `--body-file`, so backticks are not escaped:

```bash
gh pr comment <n> --body-file <file>
gh pr close <n> --delete-branch
```

The comment covers:

- which workflow and jobs fail, with the failing derivation and a short log excerpt in a code block
- why it is upstream: the Hydra `.drv` match, the upstream issue link, and the fix PR with its state or merge time
- the `nixpkgs` rev bump (`old` → `new`) and which workflows passed
- closing without a local patch, and what will unblock the next auto-update

Past examples: #1640, #1643, #1646, #1717.

## 5. Report

Never create a thread for this report. Send it into the daily thread whose id the caller gives you, and when you have no thread id, report under the channel.

Reply in Japanese with the cause, the upstream links, and the closed PR. If you reran a job, include its conclusion.
