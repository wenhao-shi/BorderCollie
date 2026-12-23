# Menu-Bar Item Design

This document defines the product and implementation contract for BorderCollie's menu-bar item. The menu-bar surface is a companion to the main window, not a replacement for it.

## Goals

- Let the user check all tracked agent usage without opening or navigating the main window.
- Preserve the app's usage semantics: show usage remaining.
- Keep the popup compact enough for frequent use from the menu bar.
- Reuse the same credential, API, timeout, and display-normalization paths as the main tracker pages.
- Avoid leaking auth implementation details or provider tokens into SwiftUI.

## Scene Model

BorderCollie is a hybrid Dock + menu-bar app. `BorderCollieApp` defines a single identifiable main `Window` and a separate SwiftUI `MenuBarExtra`:

```swift
Window("BorderCollie", id: "main") {
    ContentView()
}

MenuBarExtra {
    AgentUsageMenuBarView()
} label: {
    Image(nsImage: .borderCollieMenuBarIcon)
}
.menuBarExtraStyle(.window)
```

Use `.window` style because the popup needs lightweight layout, loading states, and multiple rows. Do not switch to a menu-style extra unless the content is reduced to simple commands only.

Closing the main window does not quit the app. `AppDelegate` returns `false` from `applicationShouldTerminateAfterLastWindowClosed` and switches the activation policy to `.accessory`, which hides the Dock icon while the menu-bar item keeps running. Use **Open BorderCollie** to restore the Dock icon and main window, or **Quit BorderCollie** / Cmd+Q to exit fully.

The example shows the original quota surface. The app injects separate [session monitors](live-agent-board-feasibility.md) for Orca chats, Codex CLI, and Claude Code. All three switches start off. Orca rows show the Codex or Antigravity icon with an accessible name. Number repeated workspace names separately for each agent. Sort requests for user input first across both agents. Each session list scrolls independently within a fixed height limit. The preview uses synthetic rows.

## Menu-bar dog

[MenuDog](../BorderCollie/AgentIcon.swift) uses four vector templates on one 22×18-point canvas, so a pose change never shifts neighboring menu-bar items. All four share the app icon's head, and a comic mark beside it shows the state. The head moves left to make room for the mark. The first matching pose wins. If any session needs user input, the dog gets an exclamation mark. Check all sources for waits before checking for work. A running session adds two sparkles. A known window at or below the red quota threshold shows the dog asleep, with closed eyes, a snot bubble, and a Z. The head appears without a mark in all other cases. Missing tiers do not count as depleted. The icon uses existing readings and adds no polling.

The [original border collie](../assets/menu-bar/border-collie/original.png) and [alternative puppy](../assets/menu-bar/puppy/original.png) have transparent backgrounds. The four `MenuDog` image sets in the asset catalog simplify the [app icon](../BorderCollie/AppIcon.icon) for the menu bar. Filled areas are the white fur, so they appear black in a light menu bar. Check any change at the real 22×18-point size: gaps under about 1 point blur. The puppy vectors remain in [assets](../assets/menu-bar/puppy). The original alpaca is unchanged.

## Layout

The popup uses a single compact column:

- Header: `Usage remaining` with a gauge icon.
- Header action: icon-only refresh button using `arrow.clockwise`, swapping to a small `ProgressView` while a refresh is in flight. Do not signal the in-flight state by dimming the icon; the window surfaces use the same swap.
- Body: one row per tracked agent, with the agent's brand icon on the left and its usage rows on the right. The agent name is carried only as an accessibility label, since the icon identifies it.
- Each usage row shows label, remaining percentage, absolute reset time, and a threshold-tinted progress bar.
- Rows fill with `.quaternary` over the popover's own material. Do not use `controlBackgroundColor`: that is the backdrop drawn *behind* controls, and it lays an opaque card on top of the material the popover already provides.
- Footer: `Open BorderCollie` and `Quit BorderCollie` (⌘Q) for the hybrid menu-bar lifecycle. These are menu-item rows — full-width hit target, hover highlight, no tint — not tinted borderless buttons, which read as links in a surface where every other menu-bar extra shows menu items.

There is no text-labeled `Refresh` button. The refresh button keeps an accessibility label and help text of `Refresh`.

Radii, spacing, and the progress tint come from `UsageDesign`; the popup shares one visual scale with the window.

Each row contains:

- Agent name, such as `Codex` or `Claude Code`.
- Compact used-usage summary.

Rows are ordered by product priority:

1. Codex
2. Claude Code
3. Antigravity

## Compact Text Contract

Compact summaries are provider-specific because the quota windows differ.

Codex:

```text
5h: 80% | 7d: 90%
```

Claude Code (`Fable` is always present; other model-scoped weekly windows follow when the API reports them):

```text
5h: 52% | 7d: 36% | Fable: 70%
```

Antigravity shows its Gemini pool. Another pool follows only once it has been used:

```text
5h: 89% | 7d: 58%
5h: 89% | 7d: 58% | 5h · Claude/GPT: 100% | 7d · Claude/GPT: 95%
```

Percentages are usage remaining. Provider-reported used percentage remains in `QuotaTier.utilization`; compact display code clamps it to `0...100`, derives remaining as `100 - used`, and rounds it to a whole percentage.

Missing compact tiers render as `--`.

## Refresh Behavior

The popup joins the shared `QuotaMonitor` loops. If no loop is active, the popup starts an immediate refresh. Codex checks every 30 seconds. Claude Code and Antigravity check every 60 seconds. Claude Code backs off for at least five minutes after HTTP 429. Antigravity starts its CLI at most every five minutes. See [Quota forecasts and alerts](quota-forecast.md).

`MenuBarUsageViewModel` owns menu-bar refresh behavior:

- Refresh all configured agents concurrently.
- Keep the configured row order after concurrent completion.
- Ignore overlapping refresh requests.
- Preserve the previous row text while a refresh is in progress.
- Use `UsageQuotaQuery` for the shared 20-second full-query timeout.

The view disables live refresh in Xcode previews and injects sample rows.

## Error States

Each row handles failure independently. One provider can show usage while another reports an unavailable state.

Normalized row messages:

| Quota state | Menu-bar text |
| --- | --- |
| Missing credentials | `Sign in required` |
| Expired credentials | `Sign in again` |
| Parse error | `Credential issue` |
| Valid credentials but failed query | `Query failed` |
| Full-query timeout | `Timed out` |

Do not show provider credential file paths, bearer tokens, raw response bodies, or auth implementation details in the menu-bar happy path.

## Extension Contract

When adding a future tracker:

- Add a provider-specific compact formatter near that provider's display helpers.
- Add a `MenuBarUsageAgent` descriptor with stable `id`, `title`, service, and compact formatter.
- Add a row-order decision in `MenuBarUsageViewModel`.
- Add tests for exact compact text, missing tiers, clamping, and error mapping.
- Keep preview data static and local.

## Test Coverage

Menu-bar behavior should be covered without live network calls:

- Exact Codex compact text.
- Exact Claude Code compact text.
- Missing compact tiers.
- Rounded and clamped percentages.
- Concurrent refresh with stable row ordering.
- Overlap prevention.
- Per-row unavailable-state mapping.

Use the project standard compile check for verification:

```sh
xcodebuild build-for-testing -project BorderCollie.xcodeproj -scheme BorderCollie -destination 'platform=macOS' -derivedDataPath /private/tmp/BorderCollieDerivedDataBuild CODE_SIGNING_ALLOWED=NO
```
