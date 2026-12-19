# BorderCollieCore

[Roadmap item 2](roadmap.md#2-extract-bordercolliecore) keeps the macOS app in Xcode and puts three independent libraries in [one local Swift package](../Packages/BorderCollieCore/Package.swift). Each library has a Swift Testing target. Each library builds independently of the app and the other libraries.

## What the app owns

- [QuotaMonitor](../BorderCollie/QuotaMonitor.swift) shares one refresh loop per enabled provider between the window and the menu bar. The app owns preferences, notification delivery, and the `quota.history.v1` data in user defaults.
- [LiveQuotaTracker](../BorderCollie/LiveQuotaView.swift) and [MenuBarUsageAgent](../BorderCollie/MenuBarUsageViewModel.swift) select the provider and the row format. The app owns icons, wording for errors, and the layout.
- [UsageDashboardModel](../BorderCollie/UsageDashboard/UsageDashboardModel.swift) and [EvaluationRunsModel](../BorderCollie/UsageDashboard/EvaluationRunsModel.swift) decide when to import history. [UsageDashboardPresentation](../BorderCollie/UsageDashboard/UsageDashboardPresentation.swift) uses the display order from [UsageAgentVisuals](../BorderCollie/UsageDashboard/UsageAgentVisuals.swift).

## BorderCollieQuota

[QuotaServices](../Packages/BorderCollieCore/Sources/BorderCollieQuota/UsageTrackingService.swift) exposes the three providers as `any UsageTrackingService`. The app passes each provider to [UsageQuotaQuery.query](../Packages/BorderCollieCore/Sources/BorderCollieQuota/UsageQuotaQuery.swift) for a bounded query. Credential resolvers, HTTP clients, request gates, and the command runner stay internal.

The library maps [SubscriptionQuota](../Packages/BorderCollieCore/Sources/BorderCollieQuota/CodexUsageModels.swift) to [UsageLimitDisplay](../Packages/BorderCollieCore/Sources/BorderCollieQuota/CodexUsageDisplay.swift). The window, menu bar, and [QuotaHistory.record](../Packages/BorderCollieCore/Sources/BorderCollieQuota/QuotaForecast.swift) use the same remaining percentage and reset rules. The app calls `markSent` after macOS accepts an alert. A [compatibility test](../Packages/BorderCollieCore/Tests/BorderCollieQuotaTests/QuotaForecastTests.swift) reads a saved alert from the original app.

## BorderCollieHistory

[UsageAnalyticsBackend.live()](../Packages/BorderCollieCore/Sources/BorderCollieHistory/UsageAnalyticsBackend.swift) and [EvaluationRunsBackend.live()](../Packages/BorderCollieCore/Sources/BorderCollieHistory/UsageEvaluationBackend.swift) each open a connection to the same [schema v4 database](../Packages/BorderCollieCore/Sources/BorderCollieHistory/UsageAnalyticsStore.swift). The path remains `~/Library/Application Support/BorderCollie/usage-analytics.sqlite3`. The app receives reports and aggregates. The store, importers, source records, and pricing engine stay internal.

[UsageAggregate.preview](../Packages/BorderCollieCore/Sources/BorderCollieHistory/UsageAggregate+Preview.swift) builds the sample in memory. The dashboard uses the sample in previews and app-hosted unit tests so it can open without reading real histories.

## BorderCollieSessions

[ClaudeSessionSource](../Packages/BorderCollieCore/Sources/BorderCollieSessions/ClaudeSessionSource.swift) reads the local CLI. [CodexSessionSource](../Packages/BorderCollieCore/Sources/BorderCollieSessions/CodexSessionSource.swift) checks loaded CLI threads on an existing local server. [OrcaSessionSource](../Packages/BorderCollieCore/Sources/BorderCollieSessions/OrcaSessionSource.swift) reads local Codex and Antigravity chat states in one Orca query. [SessionBoard](../Packages/BorderCollieCore/Sources/BorderCollieSessions/AgentSession.swift) tracks new permission prompts and Orca requests for attention. [SessionMonitor](../BorderCollie/SessionMonitor.swift) owns each provider’s switch, polling loop, and notifications. See the [session board review](live-agent-board-feasibility.md) for the supported fields and limits.

## Future processes

Keep polling in the app process. The [Claude](../Packages/BorderCollieCore/Sources/BorderCollieQuota/ClaudeUsageRequestGate.swift) and [Antigravity](../Packages/BorderCollieCore/Sources/BorderCollieQuota/AntigravityUsageRequestGate.swift) gates hold state in process memory. A second process would have independent gates. A history query can write to disk because the store migrates on open and `aggregate` calls `prepareIfNeeded` to replace the pricing catalog.

Keep future CLI snapshot types independent of provider access. The CLI must ask the running app or report the age of a saved snapshot.

## Verification

Run the package tests and compile the app and its tests without launching the app.

```sh
swift test --package-path Packages/BorderCollieCore
xcodebuild build-for-testing -project BorderCollie.xcodeproj -scheme BorderCollie -destination 'platform=macOS' -derivedDataPath /private/tmp/BorderCollieDerivedDataBuild CODE_SIGNING_ALLOWED=NO
```

To run the app-hosted unit tests after that build, use the command below. It launches the test host and excludes UI automation.

```sh
xcodebuild test-without-building -project BorderCollie.xcodeproj -scheme BorderCollie -destination 'platform=macOS' -derivedDataPath /private/tmp/BorderCollieDerivedDataBuild CODE_SIGNING_ALLOWED=NO -only-testing:BorderCollieTests
```
