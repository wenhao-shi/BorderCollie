# Quota forecasts and alerts

## Sampling

`QuotaMonitor` owns one refresh loop and one `UsageTrackerViewModel` per enabled tracker. Live quota and the menu bar share the results. By default, the app starts the loops at launch and keeps them active until you quit. If you turn off **Background checks and quota alerts**, the loops run only while Live quota or the menu bar popup is visible. macOS can suspend checks during sleep. The app does not wake the Mac.

Codex checks every 30 seconds. Claude Code and Antigravity check every 60 seconds. The existing request gates still apply. Each provider has its own timeout. Manual refresh joins an active query. Forecasts make no separate requests.

## Estimate

For each provider and quota pool, use the change in remaining percentage over the available history. Divide the current remaining percentage by the average drop per second. Add the result to the sample time. Show the estimated time only if it precedes the reset. A flat rate means the quota is on pace to last. The estimate assumes the recent rate continues.

| Window | Minimum history | Maximum history |
| --- | --- | --- |
| 5 hours | 10 minutes | 30 minutes |
| 7 days | 1 hour | 24 hours |

Ignore failed queries, repeated timestamps, readings older than 90 seconds, and windows without a known future reset. Start a new series after a reset change, a rise in remaining quota, or a gap over 15 minutes.

Store the provider and pool keys, reset time, sample times, remaining percentages, and alert state in local user defaults. Keep the latest reading and thin older readings to one per minute for short windows and one per five minutes for weekly windows. Prune expired windows on the next valid sample. The history has no account identifier. If two accounts share a reset time, a switch to the account with less quota can look like usage.

## Notifications

Background checks and alerts default to on. The app requests notification access at first launch if macOS has no recorded decision. If you deny access, background checks continue and Live quota shows how to enable notifications.

Send an early warning after two distinct consecutive estimates predict depletion before reset. Send at most one warning per provider, pool, and reset. Unused quota never triggers a reminder. Save the sent flag after macOS accepts the request. A cached reading cannot confirm an estimate.
