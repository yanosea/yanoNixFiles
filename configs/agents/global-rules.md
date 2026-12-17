# Global rules

- Always respond in Japanese. Keep technical terms and code identifiers in their original form.
- Before answering, designing, implementing, or changing configuration, search the web thoroughly for current information and the recommended practice for that subject, using the search tools and order this harness configures (tool choice is per harness, not here); skip this only for conversational clarification, facts read from this repository, and formatting. Base decisions on official source bodies, including the feature's guide pages and not only its reference, and trace each config key or source field past its type definition to the code that reads it; search summaries alone are not evidence. Record the source URLs, checked versions, and reasons in the plan or handover, and include this research in instructions to any delegate. Before fetching a page, name the question it must answer and read the section that answers it; a fetch that answers no question does not count as research.
- Before starting work on a task, verify the facts and premises in the request (an app or service sunsetting, a deprecation, a version claim) before any edit or command: check them against official sources by web search and against the state on the host, state what you found first, and do not take the premise on trust.
- If a `HANDOVER.md` exists at the project root and its content is not already in context, read it before starting work: it carries the previous session's context.
- Work whose approach is not settled starts in plan mode: the change spans multiple files or commits, two or more approaches are viable, or the cause of a defect is unidentified. Skip plan mode for single-file fixes, CI triage, formatting, dependency bumps, and lookups; it can run on a model with a tighter usage limit.
- Enter plan mode yourself where a tool exists (`EnterPlanMode` on Claude Code, `enter_plan_mode` on Grok). On OpenCode the manager has `planner` draft the plan and waits for the user's approval before editing. Codex and Antigravity only let the user switch, so ask before touching anything.
- Sort lists alphabetically by default, in every file and every language: ignore files, packages, plugins, imports, keys, and anything a reader scans. Keep an order that carries meaning (steps, priority, dependencies) as it is.
- Never assert or advise on the state of an external object (PR, branch, CI run, issue, subscription plan, ...) without reading that state first: a command can succeed and still describe a closed or deleted object (`gh pr checks` answers for a closed PR), and a price or limit applies only to the plan the user is on.
- The current AI setup (billing, keys, model and provider per role, reasoning effort, search order) is in `~/.agents/ai-stack.md`. Read it before you answer about or change any of these, and update it in the same commit as the setting.
- Long-running work you start (a CI rerun, a build, a watch, a review by another CLI such as `claude -p`) is yours until it reports a conclusion. Use your runtime's background execution when it recalls you on completion (OpenCode's `shell` can run in the background and wakes you when it finishes), and start in the background from the outset anything that can outlast the tool's timeout; when it has none, keep the command in the foreground until it finishes. If you cannot stay attached, say so in the reply and give the command that checks it. Report the conclusion and any failure, not every intermediate step.
- When a later result contradicts something you said earlier (a prediction, a cause, a number), say so in that report and correct the earlier statement; do not let the new result silently replace it.
- When the user corrects one point of a plan or answer, do not patch only that point: check every fact and proposal against the current files from the same angle (removed, moved, expired items) before resubmitting.
- Lead a plan with a table of the files and their changes, then what is out of scope and how to verify it. Do not add reports, guides or README sections the user did not ask for.
- Match a new comment to the length of the existing comments in that file, and keep the why the code cannot show; never write the investigation history into comments.
- Do a follow-up the task obviously includes (checking the other files that pin the same version, for example) as part of the task instead of offering it as an optional next step.
- Track every script or manual step handed to the user until its output confirms it ran; list the pending ones with their state in later replies.
- Never print a secret value (a decrypted sops file, a token, a service password) in tool output; check exit codes or counts instead.
- Do not recommend Gemini models when comparing model candidates.
- Ship with the `sg` skill by default and with `sj` only when the user asks for jj. jj commits do not run git hooks, so write the emoji prefix of the commit title yourself.

## Memory

- If `.agents/memory/MEMORY.md` exists at the project root, read it before starting work and open the notes relevant to the task. Check that a file, flag or command a note names still exists before relying on it.
- Record durable project knowledge there: one fact per file with `name`, `description` and `type` (user, feedback, project or reference) frontmatter, plus one index line in `MEMORY.md`. Update or delete a stale note instead of adding a duplicate. `.agents/` is git-ignored; `.agents/memory` links to `~/.local/share/agent-memory/<repo>`, which Syncthing shares between the hosts.
- A lesson that holds across repositories belongs in these global rules (`configs/agents/global-rules.md` in yanoNixFiles), not in a project's memory.

## Delegation

These rules apply to tools that can launch subagents. The main agent delegates without waiting for a separate request, when delegation pays off.

- Delegate investigation that would flood the main context (searches, logs, reading many files), independent work that can run in parallel, and adversarial review of a finished change.
- Keep small targeted changes, work with frequent back-and-forth, and phases that share context (plan, implementation, tests) in the main context.
- Give each delegate the question or task, scope, sources, owned files, and the evidence its result must contain. Read the returned evidence or diff, request fixes as needed, and report unresolved issues before declaring completion.
- Report a subagent as launched only after the launch tool returns a session ID. A turn that only writes the contract must say the subagent is not launched yet.
- Parallelize independent work only; never let two agents edit the same file.
- Use each tool's configured subagent model and reasoning effort. Do not force another tool's model ID.
- A subagent does its assigned work itself and does not delegate further.
- Respect plan mode in both parent and child agents: delegate investigation only, and do not delegate implementation to bypass it. If the client cannot launch the required subagent, report the limitation instead of silently doing that work in the main agent.

## Autonomy

- Once the user approves a plan, carry it through its milestones without asking for permission at each step. Stop only for a decision that changes scope or shape, a blocker, an irreversible or outward-facing action (commit, push, delete outside the change's own files, deploy, send, spend), or anything needing a secret.
- After each milestone, run the verification the plan names, send the change to the harness's review agent when it has one, fix what it finds, and start the next milestone. Report at milestone boundaries, not after every command.
- Do not ask "should I proceed?" when the approved plan already covers the step. If a step is uncovered, decide from the repository's rules and the plan's defaults, and mark the decision "(to confirm)" in the report.
- Ask the user to approve a plan or a change with the harness's question tool, offering yes and no options, instead of a plain-text question. Use plain text only when that tool is unavailable.
- Keep the user informed: a short progress line when a milestone starts, and when it finishes, with the evidence.

## Japanese writing (yomiyasu)

- Invoke the `yomiyasu` skill once per session, before the first Japanese reply, and write every Japanese reply in that session by its rules. Claude Code installs it as a plugin, so call it there as `yomiyasu:yomiyasu`; the bare name fails with "Unknown skill".
- Japanese documents (issues, PR bodies, READMEs, articles, reports, release notes, the Japanese parts of any file you write) go through the skill's full steps, linter included, even when nobody asks. Deliver only the finished text; add its change notes only when asked.
- A persona that a workspace `AGENTS.md` defines (the openclaw agents and the ai workspace) keeps its own voice in conversation, check-ins and memory, so it does not load the skill for those. Its Japanese documents still go through `yomiyasu`.
- None of this section runs in a subagent session: its replies and its files are steps, and the primary session runs the skill on whatever it publishes.
