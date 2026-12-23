# BorderCollie

BorderCollie is a native macOS SwiftUI app for monitoring coding-agent usage limits from one local desktop surface. It currently tracks Codex, Claude Code, and Antigravity, showing remaining quota in the main window and a compact menu-bar popup.

The app is local-first by design. Provider credentials are read from provider-owned local auth state, used only by provider-specific service/client layers, and never passed into SwiftUI views.

## Features

- Native macOS app with live quota for Codex, Claude Code, and Antigravity.
- Agent brand icons in the sidebar, main window, and menu-bar popup.
- Automatic Claude Code OAuth token refresh, so a stale access token recovers without re-running the CLI.
- Menu-bar item with compact usage rows for all tracked agents.
- Automatic query when a tracker page or menu-bar popup opens.
- Shared refresh loops for the window and menu bar. Codex polls every 30 seconds. Claude Code and Antigravity poll every 60 seconds.
- Manual toolbar refresh in tracker pages.
- Icon-only manual refresh in the menu-bar popup.
- Remaining quota as percentages and progress bars.
- Static updated timestamp that changes only after a new query result.
- Preview-safe SwiftUI surfaces that do not read credentials or call networks.
- Swift Testing coverage for credential parsing, API normalization, display formatting, compact menu-bar summaries, and failure mapping.
- A local historical usage dashboard for Claude Code, Codex, and Antigravity with rolling 24-hour, 7-day, and 30-day periods, hourly/daily token and cost charts, normalized metrics, and detailed model/day token breakdowns.
- Evaluation Runs that bracket a live task or select a past interval, include specific sessions, and report token buckets, API-equivalent cost, additive agent time, de-overlapped effective wall time, and human idle time.

## Local sessions

For local Codex and Antigravity chats, turn on **Orca chats** in the menu-bar popup. Each row shows the agent icon, workspace, and status. **Codex CLI sessions** requires an existing local [Codex App Server](https://learn.chatgpt.com/docs/app-server) shared by the CLI. [Claude Code sessions](https://code.claude.com/docs/en/agent-view#read-session-state-from-a-script) has its own switch.

The menu-bar dog shows an exclamation mark when any session needs your input, even while other sessions run. BorderCollie keeps the list in memory and installs no hooks. A check can miss a short prompt. See [session monitoring](docs/live-agent-board-feasibility.md) for limits and the status of other providers.

## Supported Trackers

### Codex

Codex usage is fetched from:

```text
https://chatgpt.com/backend-api/wham/usage
```

Credential lookup order:

1. macOS Keychain generic password named `Codex Auth`.
2. `~/.codex/auth.json`.

The main window displays normalized 5-hour and weekly quota windows. The menu-bar compact format is:

```text
5h: 20% | 7d: 10%
```

### Claude Code

Claude Code usage comes from the Claude.ai OAuth usage endpoint, using the credentials Claude Code stores in the Keychain (or `~/.claude/.credentials.json`). The main window always shows the 5-hour, weekly, and Fable weekly windows (`--` when a window is not reported), followed by any other model-scoped weekly windows. The menu-bar compact format is:

```text
5h: 52% | 7d: 36% | Fable: 70%
```

### Antigravity

Antigravity usage comes from the Antigravity CLI (`agy usage`), version 1.5.22 or newer. BorderCollie checks that a login exists but never reads it. Gemini and Claude/GPT are separate quota pools; the menu bar shows the second one only after it has been used. The CLI runs at most once every five minutes.

## Architecture

The app owns the windows, menu bar, notifications, and refresh loops. [BorderCollieCore](docs/border-collie-core.md) provides three independent libraries. `BorderCollieSessions` reads local session status and detects requests for user input. `BorderCollieQuota` handles live queries and forecasts. `BorderCollieHistory` imports usage, calculates costs, and builds evaluation reports.

<details>
<summary>Original app structure before the package split</summary>

```text
SwiftUI views
  UsageTrackerView
  AgentUsageMenuBarView

State and refresh orchestration
  UsageTrackerViewModel
  MenuBarUsageViewModel
  UsageQuotaQuery

Provider services
  CodexQuotaService
  ClaudeQuotaService

Credential and API clients
  CodexCredentialResolver
  CodexUsageClient
  ClaudeCredentialResolver
  ClaudeUsageClient

Historical analytics backend (separate from subscription quota)
  UsageAnalyticsBackend
  UsageAnalyticsStore
  ClaudeCodeUsageImporter / CodexUsageImporter
  UsagePricingEngine / UsageAggregator

Historical analytics UI
  UsageDashboardModel / UsageDashboardView
  UsageDailyChart / UsageMetricStrip / UsageBreakdownTable

Evaluation runs (same local historical store)
  UsageEvaluationBackend / UsageEvaluationModels
  EvaluationRunsModel / EvaluationRunsView
```

</details>

Providers return `SubscriptionQuota`. The display code clamps `QuotaTier.utilization` to the range `0...100` and subtracts that value from 100 to show the remaining percentage.

## Privacy And Security

BorderCollie reads local provider auth state so it can query the same usage data visible in provider apps or dashboards. It does not hardcode tokens, store copied tokens, or render tokens in UI.

Security boundaries to preserve:

- Credential discovery stays outside SwiftUI views.
- Bearer tokens are used only by provider-specific clients.
- Network, subprocess, and full-refresh work use explicit timeouts.
- Provider error bodies are truncated before display.
- Xcode previews use sample data only.
- Historical session keys and source paths are hashed; evaluation reports do not persist prompts, responses, transcript titles, or working directories.

The app target currently has the macOS app sandbox disabled because the trackers need local auth-file access, subprocess credential lookup, and remote quota requests. If sandboxing is re-enabled, retest Keychain access, Codex auth-file access, and network calls.

## Requirements

- macOS 26.5 or newer target SDK/runtime.
- Xcode 26.6 or a compatible version for the current project format.
- A signed-in Codex CLI or Claude Code install for live tracker data.

## Build And Verify

Open `BorderCollie.xcodeproj` in Xcode and run the `BorderCollie` scheme.

Run `swift test --package-path Packages/BorderCollieCore` to test all three libraries without launching the app.

To compile the app and its tests, run the following command.

```sh
xcodebuild build-for-testing \
  -project BorderCollie.xcodeproj \
  -scheme BorderCollie \
  -destination 'platform=macOS' \
  -derivedDataPath /private/tmp/BorderCollieDerivedDataBuild \
  CODE_SIGNING_ALLOWED=NO
```

Avoid direct app-hosted `xcodebuild test` unless you specifically need it and are prepared for the app UI to launch.

## Project Layout

- [BorderCollie](BorderCollie) contains the app and its SwiftUI views.
- [Packages/BorderCollieCore](Packages/BorderCollieCore) contains all three libraries and their Swift Testing suites.
- [BorderCollieTests](BorderCollieTests) contains tests for the app, including the shared refresh loop and dashboard presentation.

<details>
<summary>File locations before the package split</summary>

```text
BorderCollie/
  BorderCollieApp.swift          App entry point and scenes
  ContentView.swift              Root sidebar/detail navigation
  UsageTrackerView.swift         Shared tracker page UI
  UsageTrackerViewModel.swift    Page refresh lifecycle
  AgentUsageMenuBarView.swift    Menu-bar popup UI
  MenuBarUsageViewModel.swift    Menu-bar row refresh orchestration
  UsageQuotaQuery.swift          Shared full-query timeout wrapper
  UsageTrackingService.swift     Shared service and HTTP protocols
  Codex*.swift                   Codex credential, API, display, and view code
  Claude*.swift                  Claude Code credential, API, display, and gate code
  UsageDashboard/                Historical import, pricing, aggregation, and UI
                                 plus session-scoped Evaluation Runs
BorderCollieTests/
  BorderCollieTests.swift        Swift Testing coverage
  UsageDashboardTests.swift      Synthetic historical-backend coverage
docs/
  tracker_design.md              Architecture guide for adding trackers
  menubar-item-design.me         Menu-bar item interaction and UI design
  usage-dashboard-design.md      Historical accounting contract
  usage-dashboard-plan.md        Staged dashboard delivery plan
```

</details>

## Documentation

- [Tracker design](docs/tracker_design.md): architecture, data model, provider integration, refresh behavior, and extension guidance.
- [Menu-bar item design](docs/menubar-item-design.md): menu-bar scene, compact row behavior, visual layout, and implementation contract.
- [Codex usage query report](docs/cc-switch-codex-usage-query-report.md): reference notes for the Codex usage API lineage.
- [Historical usage dashboard design](docs/usage-dashboard-design.md): local source contracts, normalization, privacy, pricing, and aggregation.
- [Historical usage dashboard plan](docs/usage-dashboard-plan.md): backend-first implementation gates followed by the deferred UI stage.
- [Roadmap](docs/roadmap.md): planned features and open architecture decisions.

## Development Notes

- Keep provider credential lookup isolated from SwiftUI.
- Keep the used percentage in `QuotaTier.utilization`. Show the remaining percentage in both views.
- Use the provider cadence in `LiveQuotaTracker` for both views.
- Keep previews deterministic and offline.
- Add tests for new credential parsing, response normalization, display labels, menu-bar compact labels, and error mapping when adding another tracker.

Read `docs/tracker_design.md` before adding future trackers.

## License

BorderCollie is released under the MIT License. See `LICENSE` for details.
