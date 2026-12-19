import Foundation

extension UsageAggregate {
    public static let preview: UsageAggregate = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let end = Date(timeIntervalSince1970: 1_786_492_800)
        let start = calendar.date(byAdding: .day, value: -7, to: end)!
        let agents = UsageAgent.allCases
        let values: [UsageAgent: [Int64]] = [
            .claudeCode: [12_000_000, 18_000_000, 9_000_000, 22_000_000, 31_000_000, 26_000_000, 48_000_000],
            .codex: [7_000_000, 11_000_000, 15_000_000, 13_000_000, 19_000_000, 38_000_000, 29_000_000],
            .antigravity: [3_000_000, 5_000_000, 4_000_000, 9_000_000, 8_000_000, 14_000_000, 11_000_000],
        ]
        var daily: [UsageDailyPoint] = []
        var models: [UsageModelBreakdown] = []
        for agent in agents {
            let agentValues = values[agent]!
            for (index, tokens) in agentValues.enumerated() {
                let input = tokens / 5
                let cacheWrite = tokens / 10
                let cacheRead = tokens / 2
                let output = tokens - input - cacheWrite - cacheRead
                daily.append(UsageDailyPoint(
                    day: calendar.date(byAdding: .day, value: index, to: start)!,
                    agent: agent,
                    inputTokens: input,
                    cacheWriteTokens: cacheWrite,
                    cacheReadTokens: cacheRead,
                    outputTokens: output,
                    reasoningOutputTokens: tokens / 20,
                    totalTokens: tokens,
                    estimatedCostNanodollars: tokens * Int64(index + 4),
                    completeEvents: 3,
                    pricedEvents: 3
                ))
            }
            let agentDaily = daily.filter { $0.agent == agent }
            models.append(UsageModelBreakdown(
                agent: agent,
                modelID: previewModel(for: agent),
                inputTokens: agentDaily.reduce(0) { $0 + $1.inputTokens },
                cacheWriteTokens: agentDaily.reduce(0) { $0 + $1.cacheWriteTokens },
                cacheReadTokens: agentDaily.reduce(0) { $0 + $1.cacheReadTokens },
                outputTokens: agentDaily.reduce(0) { $0 + $1.outputTokens },
                reasoningOutputTokens: agentDaily.reduce(0) { $0 + $1.reasoningOutputTokens },
                totalTokens: agentValues.reduce(0, +),
                estimatedCostNanodollars: agentValues.enumerated().reduce(0) { $0 + $1.element * Int64($1.offset + 4) },
                completeEvents: 21,
                pricedEvents: 21
            ))
        }
        let total = models.reduce(0) { $0 + $1.totalTokens }
        let cost = models.reduce(0) { $0 + $1.estimatedCostNanodollars }
        return UsageAggregate(
            range: .sevenDays,
            interval: DateInterval(start: start, end: end),
            agents: Set(agents),
            inputTokens: total / 5,
            cacheWriteTokens: total / 10,
            cacheReadTokens: total / 2,
            outputTokens: total - (total / 5 + total / 10 + total / 2),
            reasoningOutputTokens: total / 20,
            totalTokens: total,
            estimatedCostNanodollars: cost,
            inputCacheHitRate: 0.625,
            outputShare: 0.2,
            chartPoints: daily.map { point in
                UsageChartPoint(
                    timestamp: point.day,
                    agent: point.agent,
                    totalTokens: point.totalTokens,
                    estimatedCostNanodollars: point.estimatedCostNanodollars,
                    completeEvents: point.completeEvents,
                    pricedEvents: point.pricedEvents
                )
            },
            daily: daily,
            models: models,
            coverage: UsageCoverage(
                totalEvents: 42,
                completeEvents: 42,
                pricedEvents: 42,
                partialEvents: 0,
                unpricedCompleteEvents: 0
            )
        )
    }()

    private static func previewModel(for agent: UsageAgent) -> String {
        switch agent {
        case .claudeCode: "claude-sonnet-5"
        case .codex: "gpt-5.6-sol"
        case .antigravity: "gemini-4-neon"
        }
    }
}
