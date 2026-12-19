# Live agent board feasibility

**2026-12-19.** [Roadmap item 3](roadmap.md#3-live-agent-board) covers Claude Code, local Codex and Antigravity chats in Orca, and Codex CLI sessions on the default shared local server. Standalone Antigravity, Orca terminals, and T3 Code remain on hold.

## First release

Turn on **Orca chats**, **Claude Code sessions**, or **Codex CLI sessions** in the menu-bar popup. Each provider checks immediately and waits five seconds after each check. Closing the popup or the main window keeps monitoring active. Turning a switch off cancels that provider’s task and clears its in-memory board. Only the switches are saved.

[ClaudeSessionSource](../Packages/BorderCollieCore/Sources/BorderCollieSessions/ClaudeSessionSource.swift) runs `claude agents --json` directly from `~/.local/bin`, `/opt/homebrew/bin`, or `/usr/local/bin`, in that order. It sets [`CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC`](https://code.claude.com/docs/en/env-vars) on the child. The read has a four-second deadline and a 512 KiB limit. The board skips `--all` to avoid importing completed background jobs. It never infers that a session finished when the session disappears.

[SessionBoard](../Packages/BorderCollieCore/Sources/BorderCollieSessions/AgentSession.swift) tracks permission waits by process ID and start time for interactive sessions. Claude background jobs use their short ID and start time. Codex CLI uses its thread ID. Orca chats use the agent and the Orca session ID. The menu shows the last directory component and the PID when available. Session names, full paths, and CLI output stay out of notifications and storage.

[SessionMonitor](../BorderCollie/SessionMonitor.swift) posts one generic local notification when a poll finds a new permission wait or a new Orca chat that needs attention. The app uses the existing macOS notification permission. The [menu-bar dog](menubar-item-design.md#menu-bar-dog) checks all sessions for user input first, then checks for running sessions, then low quota. A running session cannot hide a request for input. The app takes no action on the prompt.

A failed read replaces the list with **Unknown** and offers **Retry**. The monitor still polls automatically. An empty list covers only sessions visible to the selected source. An unrecognized wait reason or a background job marked only as blocked displays **Unknown**. A failed poll clears the visible alert but keeps the previous wait identity for deduplication. If one prompt replaces another between polls, the board cannot tell them apart.

## Constraints

- Check the applicable terms before using a data source. Use supported interfaces for local, personal use. Keep credentials, private endpoints, screen scraping, cloud services, and automatic approval decisions out of the board.
- Prioritize accurate status over lower overhead while the app runs. Keep session metadata in memory. Never log or store prompts, responses, tool content, or raw payloads.
- When BorderCollie is absent, monitoring must add zero processes and zero wait time to each agent. The same rule applies after a crash.

## Read-only sources

The versions come from local CLI checks. The interface review used vendor documentation, CLI help, and the Codex protocol schema. Tests used synthetic snapshots and a substitute CLI. An isolated run of the installed Claude Code CLI returned an empty array. The Codex checks below used a real CLI with a simulated model. Notification delivery and terminal focus remain unverified.

### Standalone Antigravity 1.6.1

[Terminal progress](https://antigravity.google/docs/cli/statusline/#terminal-progress-bar-osc-94) works automatically in Ghostty. The same yellow signal covers tool approval, questions, sign-in, workspace trust, and plan review. Ghostty hides an unchanged bar after about 15 seconds by default. A prompt can still be open when the bar disappears. Work, idle time, completion, and cancellation also share one display state.

[Agent View](https://antigravity.google/blog/agent-view-in-antigravity-cli/) can show pending approvals for sessions on a shared server. Running `agy agentview` can start that server. A normal `agy` launch remains standalone by default. Local `agy agentview --help` lists a `--needs-you` UI filter. Neither `agy server status --help` nor `agy conversations list --help` documents a subscription to approval changes in standalone sessions. [ACP](https://antigravity.google/docs/ide/extensions/acp/) starts an agent under an editor that handles its approvals. It cannot establish what a separate terminal session is waiting for.

### Claude Code 2.1.353

[Claude Code supports external status bars](https://code.claude.com/docs/en/agent-view#read-session-state-from-a-script) that poll `claude agents --json`. Run a poll only while BorderCollie runs. A live session with `status == "waiting"` and `waitingFor == "permission prompt"` needs permission. Questions, sandbox requests, worker requests, and other dialogs have distinct reasons. The background state `blocked` covers several reasons. The `--all` flag adds completed background sessions. An idle interactive session alone does not prove success.

A poll can miss a short wait. If the same session later reports no pending permission, clear the alert. A failed poll or a missing session leaves the outcome unknown. Neither case proves approval or denial.

### Codex 0.179.0

[CodexSessionSource](../Packages/BorderCollieCore/Sources/BorderCollieSessions/CodexSessionSource.swift) uses the [App Server protocol](https://learn.chatgpt.com/docs/app-server) on the current user’s Unix socket. It never starts a server. The socket path is `$CODEX_HOME/app-server-control/app-server-control.sock`. The default home is `~/.codex`. Each check has a four-second deadline, a 4 MiB receive limit, and a 1 MiB frame limit.

The client pages through `thread/loaded/list` and calls `thread/read` with `includeTurns: false`. It does not resume threads, subscribe to turns, or answer requests. The server can include the first message in `preview`. The decoder skips previews, names, and conversation content. The board keeps an ID, the directory basename, and the current status in memory.

An isolated test used Codex 0.179.0 in a pseudo-terminal with a temporary home and a local simulated model. The server reported `source: vscode` even for the CLI. The foreground CLI thread had `originator: codex-tui` and `threadSource: user`. A separate ephemeral thread generated the title. The board filters out ephemeral threads, child threads, and threads without those two source markers. The markers identify the creator. They cannot identify the current terminal emulator.

The Swift client observed idle, active, pending permission, and idle after cancellation. The CLI also emitted `OSC 7501` with a permission block. A separate automatic review trial produced no approval flag. These checks cover the tested configuration only. The app distinguishes `waitingOnApproval` from `waitingOnUserInput`. Other unrecognized states show **Unknown**.

A regular local CLI session in Ghostty is in scope when it uses the shared server. A [`--no-daemon` session](https://learn.chatgpt.com/docs/developer-commands?surface=cli), a remote server, and a separate stdio server are outside that scope. The local Orca chat process launched its own `codex app-server` while the default shared socket was absent.

### Codex and Antigravity in Orca

[OrcaSessionSource](../Packages/BorderCollieCore/Sources/BorderCollieSessions/OrcaSessionSource.swift) calls the [Orca CLI](https://github.com/stablyai/orca/blob/main/skill-guides/orca-cli.md) with `agent list --environment local --json`. One query covers both agents. The decoder accepts only local chats with `agent` equal to `codex` or `antigravity`. It skips terminals. BorderCollie never launches an agent or installs a hook. The CLI can include titles and the latest reply. The decoder skips both fields. The source rejects truncated lists, conflicting states for one session ID, and chats without an ID. Each check has a four-second deadline and a 512 KiB output limit.

Orca’s `agent list --help` says that both `blocked` and `waiting` require a person. Both show **Needs attention**. Neither proves a permission prompt. The board maps `working` to **Running**, `done` to **Finished**, and other states to **Unknown**.

A local check found two Codex chats in the same workspace. The user confirmed that the menu-bar dog tilted its head for a live question. During a live Antigravity question, Orca reported `working`, `waiting`, `working`, then `done` while Codex stayed at `working`. The Swift reader reported a request for attention during the question and cleared it after completion. Synthetic tests cover the dog pose, concurrent waits, and work across sources.

## Why hooks fail

Suppose BorderCollie crashes during a standalone Antigravity session. On the next matching tool call, [Antigravity hooks](https://antigravity.google/docs/hooks/?tab=cli) start `sh` on macOS. Even a command that checks for a socket and exits immediately starts the shell first. Removing hooks on normal quit cannot cover a crash. A tool call alone also cannot establish that a person sees a prompt.

[Codex background command hooks](https://developers.openai.com/codex/hooks/) and [Claude Code background command hooks](https://code.claude.com/docs/en/hooks#run-hooks-in-the-background) still launch processes. Another Codex handler can decide a `PermissionRequest` before the user sees it. The [Codex event list](https://github.com/openai/codex/blob/rust-v0.179.0/codex-rs/hooks/src/lib.rs#L27-L42) has no prompt-shown event. [Claude Code permission notifications](https://code.claude.com/docs/en/hooks#notification) can report a waiting prompt after about six seconds without typing in a terminal.

## Terms and existing quota access

[Google’s terms, section 6](https://antigravity.google/terms/), permit supported hooks on the unmodified runtime and restrict third-party use of its credentials. [OpenAI’s terms](https://openai.com/policies/terms-of-use/) restrict automated extraction of data or output. [OpenAI’s integration guide](https://developers.openai.com/blog/codex-as-a-platform) explicitly describes local clients and distinguishes the open-source harness from managed model services. This design uses local runtime status only. It sends no model requests and does not extract model output. This assessment applies to the described integration only.

Separately, [ClaudeUsageClient](../Packages/BorderCollieCore/Sources/BorderCollieQuota/ClaudeUsageClient.swift#L135) sends a bearer token to the usage endpoint. [ClaudeTokenRefresher](../Packages/BorderCollieCore/Sources/BorderCollieQuota/ClaudeTokenRefresher.swift#L170) can write rotated credentials back to the original store. [Anthropic’s credential rules](https://code.claude.com/docs/en/legal-and-compliance#authentication-and-credential-use) restrict developers’ handling of Claude.ai credentials. Permission for this personal quota tracker remains unresolved. Leave the tracker unchanged and keep its credential path separate from the board.

## Remaining checks

Check the user’s Ghostty launch settings against the supported server and source markers. Revisit standalone Antigravity when a supported interface can distinguish pending permission from other input in existing standalone `agy` sessions. For each provider, verify the following cases with live sessions before claiming full coverage.

- Compare automatic approval, a visible permission prompt, a question, and a cancellation. Check that the alert clears when the wait ends, including when another request is still pending. Measure missed short waits and stale alerts.
- Check a normal quit, a crash during an active turn, and a new session started without BorderCollie. Verify that monitoring adds no processes or waits in each case.
- Verify the target Ghostty split with two sessions in the same directory. [Ghostty’s AppleScript interface](https://ghostty.org/docs/features/applescript) supports terminal IDs and focus. The installed Ghostty 1.4.0 dictionary at `/Applications/Ghostty.app/Contents/Resources/Ghostty.sdef` exposes the foreground PID and TTY. A shared server PID alone cannot identify a split. Skip the jump if the match is ambiguous.
