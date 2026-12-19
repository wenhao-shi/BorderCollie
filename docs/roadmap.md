# BorderCollie Roadmap

Direction: grow from a usage dashboard into a personal agent toolbox. Today the app answers "how much did I use, how much is left". The roadmap adds "who is running, who is waiting for me, and which agent should take the next task".

This file records intent and order, not a design contract. Each item needs its own short design before implementation. Nothing here overrides `AGENTS.md`.

## Order

| # | Item | Depends on | Status |
| --- | --- | --- | --- |
| 1 | Quota forecast and alerts | - | Implemented |
| 2 | Extract `BorderCollieCore` | - | Implemented |
| 3 | Live agent board, with the menu-bar dog | 2 | Claude Code, Orca chats, and shared Codex CLI sessions, opt-in |
| 4 | `bordercollie` CLI, then MCP | 2 | Planned |
| 5 | Agent arena and eval | Runner spike; 2 for the app side | Planned |
| 6 | Skills / MCP / hooks manager | - | Planned |
| 7 | Daily report and yearly Wrapped | - | Planned |

Items 6 and 7 are independent and can be picked up at any time.

## Items

### 1. Quota forecast and alerts

[Forecasts and alerts](quota-forecast.md) use the same readings as Live quota and the menu bar. Background checks start at launch by default and continue while both views are closed. The app requests notification access on first launch and warns only about predicted depletion before reset. Item 3 uses the same macOS notification permission.

### 2. Extract `BorderCollieCore`

The quota and history libraries live in [BorderCollieCore](border-collie-core.md). `BorderCollieQuota` owns provider access and forecasts. `BorderCollieHistory` owns historical usage and evaluation reports. The app keeps the refresh loops and notifications.

### 3. Live agent board

The [session board](live-agent-board-feasibility.md) monitors local Claude Code sessions, local Codex and Antigravity chats in Orca, and Codex CLI sessions on the existing shared server. Each source has its own menu switch. Session data stays in memory. A failed check shows **Unknown**.

- Check each provider’s terms before selecting a source. Prioritize accurate status over lower overhead while BorderCollie runs. When the app is absent, monitoring must add zero processes and zero wait time to each agent.
- Use one local Orca query for both agents. Keep standalone Antigravity, Orca terminals, and T3 Code on hold.
- The menu-bar dog has four poses. Detection of stalled sessions and jumps to a verified Ghostty split remain future work.

### 4. `bordercollie` CLI, then MCP

- Commands such as `quota`, `usage --today`, and `recommend`, with JSON output, so agents can check the budget before choosing who does the work.
- The CLI must not poll providers itself: the Claude and Antigravity request gates only protect one process, so a second poller would bypass them and could bring back Claude's HTTP 429. It asks the running app, or reads its last snapshot and reports the snapshot's age.

### 5. Agent arena and eval

Goal: BorderCollie becomes the everyday tool for iterating on MCP servers and skills: start a run, see results per agent and tool version, decide what to change. Future work; nothing here is started, including the runner spike.

Two uses share one runner:

- Arena: give one task to several coding agents, then compare outcome, cost, time, and diff.
- Tool eval: measure how well agents use an MCP server and its skills, and whether a change to their design helps.

Tool eval is a matrix of agent (with model) by tool version over one task set. It answers two questions, and each comparison changes one axis only:

- Which agent does best with my tools, and at what cost? Fix the tool version.
- Did this tool version improve? Fix agent and model, and compare per task with the previous version. Show each agent separately: a change can help one and hurt another.

Rules:

- Keep a no-tools baseline, and split MCP only from skills only when it is unclear which one helps.
- Pin and record agent, model, tool, and task-set versions with every result. If anything but the tool changed, rerun the old tool version too.
- Headline numbers are pass rate and cost per success (total cost, failures included, divided by passes). Cost uses API list prices for every agent.
- Repeat every cell. Report pass rate with its spread, never a single run.
- Grade the final state of the system, not the agent's claim of success. Use a model judge only where code cannot check the result.
- Record diagnostics beside pass rate: tool selected, invalid arguments, error recovery, call count, tokens, cost, and time. Include tasks where the tool or skill should not be used.
- Keep a held-out task set, so tool descriptions are not tuned to the tests.
- Reset state for each trial, against a mock or test tenant, never production.

Boundaries:

- Do not build a runner. First candidate is Harbor: its docs cover running Claude Code and Codex, per-agent MCP servers and skills, repeated samples, and custom verifiers. Confirm with a small spike; Inspect AI is the alternative.
- BorderCollie launches local jobs, imports results, and compares them. Eval must stay runnable without it, including in CI.
- Platform-specific tasks, fixtures, and results belong in their own private repository, not here.
- Eval tasks and outputs are content. They live in user-chosen run directories, not in the analytics database.

### 6. Skills / MCP / hooks manager

- One inventory across the tracked agents: source, duplicates, version differences, enable and disable.
- Start read-only. Writes need a backup and a visible diff, because these files control what agents may do.

### 7. Daily report and yearly Wrapped

- Longest active stretch, most expensive session, cache savings, late-night share, model mix. Built from existing analytics data.
- Keep the existing rule that cost is an API-price estimate, not subscription spend.

## Architecture

The app and its local package use Swift. The diagram shows the original process proposal. Item 3 uses no hook helper. The CLI can share snapshot types with the app. Only the app links the live providers and the writable history store.

```text
BorderCollie.app (SwiftUI) ─┐
bordercollie CLI / MCP ─────┼─ BorderCollieCore (Swift package)
hook helper ────────────────┘

eval runner (separate process, existing framework) ── result files ──> app
```

- Why not rewrite the core: most non-UI source files already avoid UI frameworks, and the core is mainly Keychain, SQLite, file parsing, and HTTP. A rewrite would re-earn tested accounting behavior and add an FFI boundary.
- Why eval is different: agent SDKs, graders, and analysis tools are strongest in Python, and eval must also run headless, without this app.
- Revisit if the core must run on Linux or Windows, or if a non-Swift consumer needs to link it rather than call it.

## Considered, Not Planned

- Global session search: conflicts with the current no-content-storage rule.
- Prompt library.
