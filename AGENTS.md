# BorderCollie Project Guide

## Project Tech Stack And Environment

- App type: macOS SwiftUI app.
- Project format: Xcode project at `BorderCollie.xcodeproj`.
- Language: Swift.
- UI framework: SwiftUI with `NavigationSplitView` and native toolbars.
- Tests: Swift Testing in `Packages/BorderCollieCore/Tests` and the app-hosted `BorderCollieTests` target.
- Current deployment target: macOS 26.5.
- Current bundle identifier: `Alpard.BorderCollie`.
- App sandbox: disabled for the app target because trackers need access to local agent credentials, subprocess credential lookup, and network quota requests.

## Repository Layout

### Xcode app

- `BorderCollie/BorderCollieApp.swift`: app entry point.
- `BorderCollie/AppDelegate.swift`: keep-alive + Dock/menu-bar activation policy.
- `BorderCollie/ContentView.swift`: root sidebar/detail navigation.
- `BorderCollie/AppIcon.icon`: Icon Composer app icon (`border-collie.svg`, `glass.svg`, `glow.png`).
- `BorderCollie/UsageDesign.swift`: the shared visual scale (corner radii, spacing, metric fonts), the `MetricTile` used by every metric surface, and the quota threshold tint.
- `BorderCollie/AgentUsageMenuBarView.swift`: menu-bar usage popup UI.
- `BorderCollie/MenuBarUsageViewModel.swift`: menu-bar refresh orchestration, row state, and compact provider summaries.
- `BorderCollie/UsageLimitTrackerPreferences.swift`: durable per-provider usage-limit tracker preference keys shared by the window and menu bar.
- `BorderCollie/LiveQuotaView.swift`: the single `Live quota` page, the `LiveQuotaTracker` descriptors (service, limit mapping, cadence, copy), the toolbar refresh, and forecasts.
- `BorderCollie/QuotaMonitor.swift`: shared app-level refresh loops, sample storage, and local notifications.
- `BorderCollie/UsageTrackerViewModel.swift`: loading state, refresh lifecycle, timeout handling, and quota state.
- `BorderCollie/UsageDashboard/UsageDashboardModel.swift`: main-actor dashboard refresh, filter loading, error preservation, and preview state.
- `BorderCollie/UsageDashboard/UsageDashboardView.swift`: aggregate Usage destination, 24h/7d/30d controls, summary, coverage states, and composition.
- `BorderCollie/UsageDashboard/UsageDailyChart.swift`: hourly/daily token/cost chart, hover guides, and toggleable agent legend.
- `BorderCollie/UsageDashboard/UsageMetricStrip.swift`: normalized token, cost, input-cache-hit, and output-share metrics.
- `BorderCollie/UsageDashboard/UsageBreakdownTable.swift`: model/day usage table.
- `BorderCollie/UsageDashboard/EvaluationRunsModel.swift`: main-actor evaluation list, refresh, selection, and Start/Stop lifecycle.
- `BorderCollie/UsageDashboard/EvaluationRunsView.swift`: Evaluation Runs split view, past-range creation, session selection, and report breakdowns.

### Local Swift package

Keep all library targets in `Packages/BorderCollieCore/Package.swift` independent. Use ordinary imports in the app. Keep UI frameworks, notifications, preferences, and polling loops in the app. See `docs/border-collie-core.md`.

#### BorderCollieSessions

- `Packages/BorderCollieCore/Sources/BorderCollieSessions` reads `claude agents --json`, `orca agent list --environment local --json`, and the existing local Codex App Server. Use one Orca listing for local Codex and Antigravity chats. Track each chat by agent and Orca session ID. Skip titles and replies. For the shared server, read loaded TUI threads only. Never resume a thread or retain its preview. Use synthetic sessions in tests.
- `BorderCollie/SessionMonitor.swift` and `BorderCollie/SessionMenu.swift` own the independent opt-in loops, alerts, and menu. Keep session monitoring independent of quota and history. Any session that needs user input takes priority over running sessions across all sources.
- Keep session metadata in memory. Never infer permission from a tool call or an unspecified wait. See `docs/live-agent-board-feasibility.md` before adding sources.

#### BorderCollieQuota

- `Packages/BorderCollieCore/Sources/BorderCollieQuota/UsageQuotaQuery.swift`: shared timeout wrapper for quota queries.
- `Packages/BorderCollieCore/Sources/BorderCollieQuota/QuotaForecast.swift`: per-window history, projection, and alert rules. See `docs/quota-forecast.md`.
- `Packages/BorderCollieCore/Sources/BorderCollieQuota/UsageTrackingService.swift`: live providers in `QuotaServices`, the public `UsageTrackingService` protocol, and the internal HTTP client protocol.
- `Packages/BorderCollieCore/Sources/BorderCollieQuota/CodexQuotaService.swift`: coordinates credentials and quota client.
- `Packages/BorderCollieCore/Sources/BorderCollieQuota/CodexCredentialResolver.swift`: Codex credential discovery and parsing.
- `Packages/BorderCollieCore/Sources/BorderCollieQuota/CodexUsageClient.swift`: Codex quota HTTP client and response normalization.
- `Packages/BorderCollieCore/Sources/BorderCollieQuota/ClaudeQuotaService.swift`: coordinates Claude Code credentials and quota client.
- `Packages/BorderCollieCore/Sources/BorderCollieQuota/ClaudeCredentialResolver.swift`: Claude Code OAuth credential discovery from Keychain and `~/.claude/.credentials.json`.
- `Packages/BorderCollieCore/Sources/BorderCollieQuota/ClaudeUsageRequestGate.swift`: shared Claude usage cache and 429 cooldown.
- `Packages/BorderCollieCore/Sources/BorderCollieQuota/ClaudeUsageClient.swift`: Claude Code OAuth usage client and response normalization.
- `Packages/BorderCollieCore/Sources/BorderCollieQuota/AntigravityQuotaService.swift`: coordinates the Antigravity sign-in check, request gate, and CLI client.
- `Packages/BorderCollieCore/Sources/BorderCollieQuota/AntigravitySignInProbe.swift`: prompt-free check that agy has a stored login; never reads the login itself.
- `Packages/BorderCollieCore/Sources/BorderCollieQuota/AntigravityCommandRunner.swift`: bounded, non-interactive `agy` subprocess, including cleanup of its process group.
- `Packages/BorderCollieCore/Sources/BorderCollieQuota/AntigravityUsageClient.swift`: `agy` discovery, version check, `agy usage` parsing, and failure mapping.
- `Packages/BorderCollieCore/Sources/BorderCollieQuota/AntigravityUsageRequestGate.swift`: shared Antigravity usage cache, single-flight, and retry interval.
- `Packages/BorderCollieCore/Sources/BorderCollieQuota/AntigravityUsageDisplay.swift`: quota-pool naming and window/menu-bar row selection.
- `Packages/BorderCollieCore/Sources/BorderCollieQuota/CodexUsageModels.swift`: normalized quota models and shared formatting helpers.
- `Packages/BorderCollieCore/Sources/BorderCollieQuota/CodexUsageDisplay.swift`: display-policy helpers for usage rows.
- `Packages/BorderCollieCore/Sources/BorderCollieQuota/ClaudeUsageDisplay.swift`: Claude Code session/weekly usage row labels, the pinned Fable weekly window, and model-name normalization for model-scoped weekly windows.
- `Packages/BorderCollieCore/Sources/BorderCollieQuota/ClaudeTokenRefresher.swift` refreshes and persists rotated Claude tokens.

#### BorderCollieHistory

- `Packages/BorderCollieCore/Sources/BorderCollieHistory/UsageAnalyticsModels.swift`: canonical historical token, pricing, coverage, and aggregate models.
- `Packages/BorderCollieCore/Sources/BorderCollieHistory/UsageAnalyticsStore.swift`: actor-isolated local SQLite schema, transactions, checkpoints, and range reads.
- `Packages/BorderCollieCore/Sources/BorderCollieHistory/UsageImporters.swift`: incremental Claude Code, Codex, and Antigravity history importers.
- `Packages/BorderCollieCore/Sources/BorderCollieHistory/AntigravityModelLookup.swift`: read-only recovery of model names missing from older Antigravity transcripts.
- `Packages/BorderCollieCore/Sources/BorderCollieHistory/UsagePricing.swift`: model aliases and effective-dated official token pricing.
- `Packages/BorderCollieCore/Sources/BorderCollieHistory/UsageAnalyticsBackend.swift`: import, repricing, local-calendar filtering, and aggregation coordinator.
- `Packages/BorderCollieCore/Sources/BorderCollieHistory/UsageEvaluationModels.swift`: evaluation run, session, active-turn, timing-quality, and report models.
- `Packages/BorderCollieCore/Sources/BorderCollieHistory/UsageEvaluationBackend.swift`: evaluation persistence coordination, session discovery, and overlap-aware aggregation.
- `Packages/BorderCollieCore/Sources/BorderCollieHistory/UsageImportSupport.swift` reads records, hashes source paths, and converts timestamps.
- `Packages/BorderCollieCore/Sources/BorderCollieHistory/UsageAggregate+Preview.swift` provides the synthetic dashboard sample.

### Design guides

- `docs/tracker_design.md`: design guide for adding future usage trackers.
- `docs/menubar-item-design.md`: design contract for the menu-bar companion surface.
- `docs/usage-dashboard-design.md`: historical accounting and privacy contract.
- `docs/usage-dashboard-plan.md`: backend-first delivery and validation gates.
- `docs/roadmap.md`: planned features, their order, and open architecture decisions.

## Common Commands

Run the session, quota, and history tests without launching the app.

```sh
swift test --package-path Packages/BorderCollieCore
```

Use this to build and launch the current Debug app:

```sh
./script/build_and_run.sh
```

Use this for non-launching compile verification:

```sh
xcodebuild build-for-testing -project BorderCollie.xcodeproj -scheme BorderCollie -destination 'platform=macOS' -derivedDataPath /private/tmp/BorderCollieDerivedDataBuild CODE_SIGNING_ALLOWED=NO
```

Avoid direct app-hosted `xcodebuild test` unless you specifically need it and are prepared for the app UI to launch.

## Current Usage Tracker Standard

- Every tracked provider is a section on the one `Live quota` page, in order Codex, Claude Code, Antigravity. Do not give a tracker its own sidebar destination.
- A user can disable each provider from the Trackers menu in the Live quota toolbar. A disabled provider is hidden from both Live quota and the menu-bar popup, and it must not make quota requests.
- Each provider keeps its own view model, cadence, and failure state; one provider failing must never blank another.
- When Live quota opens, start the shared loops or use the current readings if the loops already run.
- Use the same loops for the menu bar. Start background checks by default at launch. Request notification access on first launch. Alert only for predicted depletion before reset. If the user disables background checks, stop the loops when both views close.
- Closing the main window keeps the gauge menu-bar item alive and hides the Dock icon.
- Refresh automatically every 30 seconds by default; Claude Code uses a 60-second cadence plus a shared 429/cache gate. Antigravity polls every 60 seconds but starts `agy` at most every 5 minutes.
- Keep manual Refresh in the top toolbar, refreshing every tracker; a tracker in a failure state also offers an inline Refresh beside its message.
- Keep manual refresh in the menu-bar popup as an icon-only button.
- Show usage remaining in percentages and progress bars.
- The menu-bar popup shows all tracked agents in compact remaining format: `Codex 5h: 80% | 7d: 90%` and `Claude Code 5h: 52% | 7d: 36% | Fable: 70%`.
- Claude Code always lists `5h`, `7d`, and `7d · Fable` (missing → `--`), then any other model-scoped weekly windows the API reports.
- Antigravity reports separate quota pools. Gemini is primary and uses the plain `5h` / `7d` labels; other pools are labelled (`5h · Claude/GPT`). The window lists every pool; the menu bar hides a non-Gemini pool until it has been used. Never merge pools into one number.
- Quota bars are `QuotaProgressBar` (shared by window and menu bar), a drawn bar rather than a native `ProgressView`, because it shows two values on one line: quota left (`remainingPercentage`) and the window's wall-clock time left (`UsageLimitDisplay.timeRemainingPercentage`), both on the remaining scale. The fill always starts at the leading edge, is tinted by `Double.quotaTint`, and its length is the quota left. A thin vertical mark is the time left. Fill past the mark = under pace; fill short of it = will run out before reset. Do not cover the fill with a neutral time segment: usage on pace then draws an all-grey bar that looks disabled. Colour only reinforces the percentage text; it is never the sole channel — the time left is also in the tooltip and accessibility value.
- Window length comes from the tier name (`QuotaWindowLength`); unknown length, unknown reset, or a reset already passed → no mark rather than a wrong one. Time left moves with the clock (one-minute `TimelineView`), not with refreshes.
- Keep updated time static until the next refresh.
- Do not show auth implementation details in any user-facing string, happy path or error path. "Not signed in to Codex", not "No Codex OAuth credentials".
- Disable live refresh/network behavior in previews.
- The window renders quota in a grouped `Form`; the menu bar uses the compact `UsageLimitsGrid`. The two layouts are deliberately different — a 360-point popover and a full-width pane do not want the same one. Shared *wording* lives on `UsageLimitDisplay` (`percentageText`, `resetLabel(for:)`), which is the thing that must not drift.

## Presentation Standard

- Every radius, spacing value, and metric font comes from `UsageDesign`. Do not introduce a new literal; add a token or reuse one.
- Rounded shapes use `.continuous`. `RoundedRectangle(cornerRadius:)` alone defaults to `.circular`, which is not the curve AppKit draws.
- One metric presentation: `MetricTile`. It draws no background; containers supply one, normally a `GroupBox`.
- Titled containers are `GroupBox`, not a `Text(...).font(.headline)` stacked above a `.quaternary` rectangle.
- Sentence case everywhere. No all-caps labels — they appear nowhere in macOS system UI.
- Display-size numbers use SF Pro at a regular weight (`Font.heroValue`), not SF Rounded.
- Numbers that change on refresh use `.contentTransition(.numericText())`.
- Empty and error states are `ContentUnavailableView` with a recovery action.
- The window owns its size contract at the `Window` scene. Detail views must not declare their own `minWidth`, or selecting a sidebar item rewrites the window's minimum size.
- Nothing may nest a scroll view inside another. `Table` brings its own, so either size it to its rows or let it own the pane.

## Historical Usage Backend Standard

- Keep historical analytics separate from `SubscriptionQuota` and quota polling.
- Track Claude Code, Codex, and Antigravity only; Cursor, OpenCode, and Pi are not historical sources. Schema v4 purges any stored OpenCode/Pi rows.
- Preserve disjoint `in`, `cache-write`, `cache-read`, and `out` buckets; reasoning is a subset of `out`.
- Store partial events but exclude them from complete-token and cost totals.
- Commit imported events and checkpoints atomically in `UsageAnalyticsStore`.
- Keep source paths hashed and never persist prompts, responses, tool content, credentials, or raw JSON records.
- Price only with effective-dated official first-party rules. Unknown gateway models remain unpriced, and source-reported cost remains separate.
- Historical refresh is user/screen driven and does not join the 30-second quota loop.
- The Usage screen uses an exact rolling 24-hour period plus local-calendar 7-day and 30-day periods, and keeps filter state window-scoped with `@SceneStorage`.
- Dashboard previews must inject synthetic aggregates and never open the live analytics store or scan agent histories.
- Evaluation Runs scope historical usage by explicit time interval and hashed session key; they do not include subscription-quota utilization.
- Active time spans human submission through terminal agent completion, including tools and waits but excluding the following human idle gap.
- Codex timing is exact from explicit source markers; Claude Code and Antigravity timing is inferred from message boundaries and must stay labeled as inferred.
- Merge overlapping intervals within each session before adding Agent time; union all selected-session intervals for Effective wall time.
- Read `docs/usage-dashboard-design.md` before changing import, pricing, or aggregation semantics.

## Common Errors And Pitfalls

### Symptom: app UI pops up or test command hangs

- Root cause: app-hosted macOS tests can launch the app process.
- Fix: use `xcodebuild build-for-testing` for compile verification.
- Prevention: keep model/client logic unit-testable and avoid requiring full app launches for basic checks.

### Symptom: Codex query spins forever

- Root cause: missing timeout, blocking credential lookup, or overlapping refreshes.
- Fix: preserve the Keychain timeout, HTTP timeout, full refresh timeout, and `isLoading` guard.
- Prevention: future trackers must use explicit timeouts for file, subprocess, and network work.

### Symptom: preview tries to query real credentials or network

- Root cause: preview instantiated the live view model and auto-refresh loop.
- Fix: inject sample quota data and pass `runsAutoRefresh: false`.
- Prevention: every tracker and menu-bar preview should use local sample data only.

### Symptom: `#Preview` macro fails in sandboxed command-line build

- Root cause: Swift preview macro plugin server can fail under the sandbox.
- Fix: use `PreviewProvider`.
- Prevention: prefer `PreviewProvider` in this project until the macro-server environment is known to be stable.


### Symptom: Claude Code tracker returns HTTP 429 after frequent refresh

- Root cause: Anthropic's `/api/oauth/usage` endpoint rate-limits aggressive polling; BorderCollie's default 30-second cadence is too fast for Claude.
- Fix: keep Claude page auto-refresh at 60 seconds and let `ClaudeUsageRequestGate` cache successes and cool down for at least 300 seconds after 429.
- Prevention: do not poll the Claude OAuth usage endpoint more often than about once every 60 seconds across the app window and menu bar.

### Symptom: Keychain password prompt keeps returning and quota stalls

- Root cause: Claude Code maintains `Claude Code-credentials` with `/usr/bin/security`, and its rewrites (every CLI token refresh) leave the item's partition list at `apple-tool:` only. That silently revokes any "Always Allow" given to BorderCollie, so a Security-framework read prompts again. `SecItemCopyMatching` blocks its thread until the prompt is answered (`kSecUseAuthenticationUIFail` does not suppress it on the login keychain, and the dialog outlives a killed caller). The old task-group timeout could not fire past a blocked child, so the window and the whole menu bar (Codex included) froze for the dialog's lifetime. Both pollers then fetched together, which risked a 429 and a 5-minute cooldown.
- Fix: read and write the item only through `/usr/bin/security`. Writes go through `security -i` on stdin with `-X <hex>`, so the token stays out of `argv`. Look up the account with an attributes-only query, which never prompts. `UsageQuotaQuery` abandons a stuck provider at its deadline. `ClaudeQuotaService` checks the gate before touching the keychain and is single-flight through `ClaudeUsageRequestGate.singleFlight`.
- Prevention: never read a third-party CLI's keychain secret with `SecItemCopyMatching` from a background poller. Inspect an item's trust with `security dump-keychain -a` (look at `partition_id` and `applications`).

### Symptom: Antigravity check opens a browser, spends quota, or leaves processes

- Root cause: `agy -p /usage` can fall back to a browser sign-in, and on some versions runs as a billed prompt. `agy usage` may start stdio MCP servers that outlive it and hold its output pipes open.
- Fix: run only `agy usage --output-format json`, only on agy 1.5.22+, and only after `AntigravitySignInProbe` finds a stored login in an unlocked keychain. `AntigravityCommandRunner` finishes on process exit rather than pipe EOF and terminates the child's process group.
- Prevention: never add a `-p /usage` fallback, never read agy's keychain secret, and never show agy's own error text.

### Symptom: Antigravity fails behind a proxy that only macOS knows about

- Root cause: agy reads proxy environment variables, not the macOS proxy settings that `URLSession` follows, and a Finder-launched app has no shell environment.
- Fix: not handled yet. A fix belongs in `AntigravityCommandRunner`, which builds the child's environment.

### Symptom: `RuleMark` chain fails with "no member 'lineStyle'" on `some Chart3DContent`

- Root cause: on macOS 26 `RuleMark` conforms to both `ChartContent` and `Chart3DContent`, and `foregroundStyle(_:)` exists on both. Leading a modifier chain with it resolves the whole chain to the 3D overload.
- Fix: apply a 2D-only modifier first (`lineStyle`), or pin the builder result to `some ChartContent`.
- Prevention: when a mark type is shared between 2D and 3D charts, do not start its chain with an ambiguous modifier.

### Symptom: stacked chart series jump when one agent is idle

- Root cause: Swift Charts stacks by matching x values, and agents only produce chart points for buckets they were active in.
- Fix: `UsageChartInteraction.densified(series:)` puts every series on the union of all timestamps, filling absences with zero, before smoothing.
- Prevention: any new series added to the chart must go through the same grid.

### Symptom: usage percentage appears inverted

- Root cause: display code renders provider-reported used percentage directly, turning a remaining-quota product value into consumed usage.
- Fix: store provider value as `QuotaTier.utilization`, clamp it to `0...100`, and derive the displayed remaining value as `100 - used` in shared display policy.
- Prevention: document each provider's percentage semantics before normalizing.

### Symptom: "Updated" time changes every second

- Root cause: using relative date display.
- Fix: show a static time based on `queriedAt`.
- Prevention: updated timestamps should change only when refresh produces a new query result.

### Symptom: credential lookup fails after re-enabling sandbox

- Root cause: sandbox restrictions block user auth files, Keychain subprocesses, or network access.
- Fix: keep sandbox disabled or add an explicit entitlement strategy.
- Prevention: retest Keychain, `~/.codex/auth.json`, Claude Code Keychain/`~/.claude/.credentials.json`, and remote usage calls when changing signing or sandbox settings.

### Symptom: Claude Code `7d · Fable` shows `--` on a Fable plan

- Root cause: the live response reports Fable only in `limits` (flat `seven_day_<model>` keys are `null`), and that entry carries `is_active: false`. `is_active` marks the window currently closest to binding (`weekly_all` is `false` too), not whether the limit exists.
- Fix: never filter `limits` entries on `is_active`.
- Prevention: `claudeUsageClientKeepsNonBindingScopedWindows` pins the captured response shape.

### Symptom: Claude Code shows two Fable (or Opus/Sonnet) weekly rows

- Root cause: the usage API names the same model-scoped window differently in the flat `seven_day_<model>` keys and the structured `limits` array (e.g. `fable` vs `Claude Fable 5.2` / `claude-fable-5-2`).
- Fix: both paths go through `ClaudeUsageLimitKind.normalizedModelName`, which collapses any name containing a known family (`fable`, `mythos`, `opus`, `sonnet`, `haiku`) to that family.
- Prevention: add new model families to `modelFamilies` rather than special-casing names in the client.

## Key Technical Decision Records

### Decision: normalize tracker output into `SubscriptionQuota`

- Context: different agents may expose usage through different APIs, files, or CLI commands.
- Alternatives considered: render each provider response directly in SwiftUI.
- Rationale: one normalized model keeps UI consistent and makes future tracker additions testable.

### Decision: derive remaining percentage in display policy

- Context: Codex reports used percentage, and Claude reports utilization with the same meaning.
- Alternatives considered: render the provider-reported used percentage directly in the live-quota surfaces.
- Rationale: retaining provider semantics in `QuotaTier.utilization` while deriving remaining percentage in shared display policy keeps bars and labels aligned with the product contract.

### Decision: fixed 30-second auto refresh

- Context: the user should not need to click Refresh during normal operation.
- Alternatives considered: user-selectable 5s, 30s, or 1m cadence.
- Rationale: a fixed cadence keeps the UI simpler and avoids unnecessary provider polling choices.


### Decision: Claude Code uses a slower refresh and shared request gate

- Context: Claude Code's OAuth usage endpoint returns HTTP 429 under the shared 30-second auto-refresh cadence.
- Alternatives considered: keep a 300-second page cadence, slow every tracker, or keep 30 seconds and surface 429 errors.
- Rationale: Codex tolerates 30-second polling; Claude uses a 60-second page cadence plus a process-wide cache and ≥300-second 429 cooldown so the menu-bar loop does not burn the token budget.


### Decision: Antigravity quota comes from the `agy` CLI

- Context: Antigravity's quota endpoint needs the Google login agy keeps in the keychain.
- Alternatives considered: read that token and call the endpoint directly; `agy -p /usage` for older CLI versions.
- Rationale: agy already authenticates and refreshes silently, so BorderCollie never handles a Google token. The cost is a multi-second process launch, hence the 5-minute shared gate. A failed check keeps the last reading for up to 15 minutes.

### Decision: manual refresh belongs in the toolbar

- Context: manual refresh is a fallback action, not content.
- Alternatives considered: place Refresh inside the detail page header.
- Rationale: toolbar placement is more native for a macOS command and keeps the page focused on usage data.

### Decision: disable live auto refresh in previews

- Context: previews should be fast, deterministic, and safe.
- Alternatives considered: let previews use the live view model.
- Rationale: live previews would read local credentials and call remote APIs.

### Decision: use `build-for-testing` as the default verification command

- Context: direct app-hosted tests launched the UI and could hang after assertions passed.
- Alternatives considered: run full `xcodebuild test` after every change.
- Rationale: `build-for-testing` catches compile errors without disrupting the desktop session.

### Decision: one `Live quota` page, one section per tracker

- Context: each provider had its own sidebar destination, so comparing two providers cost a navigation, and the shared `UsageTrackerView` carried the per-provider copy as a dozen loose string parameters.
- Alternatives considered: keeping the per-provider pages; a single view model querying all three (which is what the menu bar's `MenuBarUsageViewModel` does).
- Rationale: quota is read by comparison, so the providers belong on one page. Each section still owns a separate `UsageTrackerViewModel` and its own refresh loop — one provider signed out or rate-limited must never blank another, and Claude's 60-second cadence must not drag Codex to it. Per-provider copy moved onto `LiveQuotaTracker`/`UsageTrackerCopy` beside the descriptor.

### Decision: add a SwiftUI `MenuBarExtra` companion

- Context: usage should be visible without navigating the main window.
- Alternatives considered: AppKit `NSStatusItem` or replacing the regular app with a menu-bar-only utility.
- Rationale: `MenuBarExtra` with `.window` style preserves the existing Dock app while providing enough room for compact async usage rows.

### Decision: compact menu-bar summaries reuse normalized quota data

- Context: the menu-bar popup needs all tracked agents in a short format.
- Alternatives considered: provider-specific menu calls or rendering the full tracker cards in miniature.
- Rationale: compact formatters keep provider labels short while sharing the same credential, timeout, and percentage-normalization behavior as the main tracker views.

### Decision: Cursor tracker removed

- Context: the Cursor subscription was merged into another subscription, so its standalone monthly `Auto + Composer` / `API` quota no longer exists.
- Alternatives considered: keep the tracker behind a default-off toggle.
- Rationale: dead provider code still reads `state.vscdb` and calls a retired dashboard endpoint; removing it (services, display, icon, preference key, tests) keeps Live quota and the menu bar to providers with real quota. A stale `usageLimitTracker.cursor.isEnabled` default may linger in user defaults; nothing reads it.

### Decision: OpenCode and Pi history support removed

- Context: only Claude Code and Codex are in use; the other two importers added a SQLite reader, two agent cases, and icons for no data.
- Alternatives considered: keep the importers but hide the agents in the UI.
- Rationale: removing `UsageAgent.openCode`/`.pi` keeps every agent switch honest. Stored rows with those agents would no longer decode, so the v3→v4 store migration deletes them from `usage_event`, `usage_active_turn`, and `import_checkpoint` instead of letting one stale row fail every read.

### Decision: Fable weekly window is pinned for Claude Code

- Context: Fable plans carry a separate model-scoped weekly limit that the user wants visible at all times, not only when the API happens to report it.
- Alternatives considered: show it only when present (the generic model-tier path), which hides it entirely on a missing or renamed field.
- Rationale: `ClaudeUsageLimitKind.fableWeek` sits beside `5h` and `7d`, so a missing value renders `--` instead of disappearing, matching how the account-wide windows behave.


### Decision: Claude Code uses Claude.ai OAuth usage

- Context: Claude Code stores Claude.ai OAuth credentials in the macOS Keychain item `Claude Code-credentials` (with `~/.claude/.credentials.json` as a fallback), and Anthropic exposes session/weekly utilization through `GET /api/oauth/usage`.
- Alternatives considered: scrape claude.ai cookies/session keys, parse local JSONL session logs, or require an Anthropic Console Admin API key.
- Rationale: the Claude Code OAuth token plus `/api/oauth/usage` matches the personal Pro/Max rate-limit windows with no extra setup and reuses the same used-percentage UX as Codex.

## Future Tracker Guidance

Read `docs/tracker_design.md` before adding another tracker.

Read `docs/menubar-item-design.md` before changing the menu-bar companion UI or adding another tracker row there.

### Decision: overlaid solid lines over faint fills, not stacked areas

- Context: the original chart overlaid four `AreaMark`s at 0.22 alpha from a shared zero baseline, which composited into tints belonging to no series with a reading order set by draw order. That was briefly fixed by stacking, then replaced by this on a reference design.
- Alternatives considered: stacked areas (shipped briefly — truthful, since the series do sum to a meaningful quantity, but it buries per-series comparison and forces every read through the running total).
- Rationale: a full-strength `LineMark` per agent carries series identity, which frees the fill to be atmosphere at 0.32→0.05. The overlap objection applies to fills that are the *only* channel; it does not apply once a solid line sits on top. **This is the invariant to preserve** — do not raise fill alpha or lower line contrast to where the fill becomes primary.
- Consequence: areas and lines are drawn in two separate passes so a later agent's fill cannot cover an earlier agent's line.
- Selection stays x-only even though screen y is meaningful again without stacking: a callout reporting every series at the selected x is more useful than one reporting whichever series the pointer landed nearest.

### Decision: the agent filter is a toolbar menu, not the chart legend

- Context: the legend's colour dots mutated `enabledAgents`, which re-runs the store aggregate — a query-scope control with no hover, focus ring, or any affordance that it was clickable.
- Alternatives considered: `Toggle`s with `.toggleStyle(.button)` in a `ControlGroup`.
- Rationale: period and agents both scope the query, so they belong together in the toolbar; metric and grouping choose a view of the result and stay inline. The chart keeps a plain, non-interactive legend in its header, beside the metric picker.

### Decision: Evaluations keeps `HSplitView` rather than becoming a third column

- Context: the run list used `.listStyle(.sidebar)` inside the detail column, putting a second thing that looks like a source list beside the real one.
- Alternatives considered: promoting it to a three-column `NavigationSplitView`.
- Rationale: nesting a `NavigationSplitView` inside another one's detail column fights over toolbar merging and column visibility, and the other four sidebar destinations have nothing to put in a content column. `HSplitView` is a real `NSSplitView`; the defect was the sidebar styling, so that is what changed (`.listStyle(.inset)`), along with moving the run name to `navigationTitle` and Stop into the toolbar.

### Decision: import issues open a popover instead of listing four in the footer

- Context: `prefix(4)` truncated the list with no way to reach the rest, and at caption weight an `xmark.octagon` read the same as a timestamp.
- Alternatives considered: an alert on refresh.
- Rationale: import failures are about the index, not about the numbers on screen; coverage caveats stay in the footer because they qualify those numbers. The popover shows every issue.

### Decision: the app icon is an Icon Composer document

- Context: the flattened PNG icon set could not pick up Liquid Glass, so the icon looked rough next to system apps.
- Rationale: `AppIcon.icon` keeps the dog, glass, and glow as separate layers. The system refracts the glow at the glass edge on macOS 27; macOS 26 shows the same icon without that refraction.
- Keep `glass.svg` about 5 px inside the 1024 px icon outline. Where the glass touches the canvas edge, the system stops refracting and the corners show broken streaks.
- `glow.png` is a blurred copy of `border-collie.svg`. Regenerate it when the dog changes.

When adding future trackers, preserve:

- normalized quota model,
- 30-second auto refresh,
- toolbar refresh fallback,
- menu-bar refresh fallback,
- split quota/time bars,
- compact menu-bar summary rows,
- static updated timestamp,
- credential isolation outside SwiftUI,
- injected clients for tests,
- preview-only sample data.

## Maintenance Notes

- Do not commit credentials, auth files, tokens, or local DerivedData.
- Do not revert user UI tweaks without asking.
- Keep comments sparse and focused on non-obvious behavior.
- Update this file after significant architecture or workflow changes.
