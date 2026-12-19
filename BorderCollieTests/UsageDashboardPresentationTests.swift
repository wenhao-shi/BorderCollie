import Foundation
import Testing
@testable import BorderCollie
@testable import BorderCollieHistory

struct UsageDashboardPresentationTests {
    @Test func summariesIncludeUnpricedAgentsOnlyInTokenShares() throws {
        let aggregate = try aggregate([
            event(.claudeCode, hour: 14, units: 10, cost: 1_000),
            event(.codex, hour: 15, units: 1)
        ])
        let summaries = UsageDashboardPresentation.agentSummaries(from: aggregate)
        #expect(summaries.map(\.agent) == [.codex, .claudeCode])
        #expect(summaries.first { $0.agent == .codex }?.hasPartialPricing == true)
        #expect(summaries.map { $0.share(of: aggregate, metric: .tokens) }.reduce(0, +) == 1)
        #expect(summaries.map { $0.share(of: aggregate, metric: .cost) } == [0, 1])
        #expect(UsageDashboardPresentation.chartAgents(from: aggregate, metric: .cost) == [.claudeCode])
        #expect(UsageDashboardPresentation.chartAgents(from: aggregate, metric: .tokens) == [.codex, .claudeCode])
        let day = try #require(UsageDashboardPresentation.dayBreakdown(from: aggregate).first)
        #expect(day.completeEvents == 2)
        #expect(day.inputTokens == 11)
        #expect(day.cacheWriteTokens == 22)
        #expect(day.cacheReadTokens == 33)
        #expect(day.outputTokens == 44)
        #expect(day.inputCacheHitRate == 0.5)
        #expect(day.outputShare == 0.4)
    }

    @Test func rollingDayShowsBothCalendarDays() throws {
        let aggregate = try aggregate([
            event(.codex, hour: 13, units: 2),
            event(.codex, hour: 30, units: 2)
        ], startHour: 12)
        let days = UsageDashboardPresentation.dayBreakdown(from: aggregate)
        #expect(days.count == 2)
        #expect(days.allSatisfy { $0.totalTokens == 20 })
    }

    private func aggregate(_ events: [UsageEvent], startHour: TimeInterval = 0) throws -> UsageAggregate {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return try UsageAggregator().aggregate(
            events: events, range: .oneDay,
            interval: DateInterval(start: Date(timeIntervalSince1970: startHour * 3_600), duration: 86_400),
            agents: Set(UsageAgent.allCases), calendar: calendar
        )
    }

    private func event(_ agent: UsageAgent, hour: Int64, units: Int64, cost: Int64? = nil) throws -> UsageEvent {
        var event = try UsageEvent.normalized(
            agent: agent, pricingAuthority: .openAI, rawProviderID: nil, rawModelID: "test",
            canonicalModelID: nil, occurredAtMilliseconds: hour * 3_600_000,
            inputTokens: units, cacheWriteTokens: units * 2, cacheReadTokens: units * 3,
            outputTokens: units * 4, sourceTotalTokens: units * 10,
            sourceKey: "test", sourceID: String(hour), sourceSchemaVersion: "test", importerVersion: 1
        )
        event.estimatedAPICostNanodollars = cost
        return event
    }

    @Test func chartSelectionSnapsToTheNearestSampleOnEitherSide() throws {
        let start = Date(timeIntervalSince1970: 1_000)
        let grid = [start, start.addingTimeInterval(100), start.addingTimeInterval(200)]

        #expect(
            UsageChartInteraction.nearestDate(to: start.addingTimeInterval(40), in: grid) == grid[0]
        )
        #expect(
            UsageChartInteraction.nearestDate(to: start.addingTimeInterval(60), in: grid) == grid[1]
        )
        // Outside the domain on either side clamps to the end sample rather
        // than returning nothing, so a pointer just past the last bucket still
        // reads that bucket.
        #expect(
            UsageChartInteraction.nearestDate(to: start.addingTimeInterval(-500), in: grid) == grid[0]
        )
        #expect(
            UsageChartInteraction.nearestDate(to: start.addingTimeInterval(900), in: grid) == grid[2]
        )
        #expect(UsageChartInteraction.nearestDate(to: start, in: []) == nil)
    }

    @Test func chartDensifyGivesEverySeriesTheSameDateGrid() throws {
        let start = Date(timeIntervalSince1970: 1_000)
        let middle = start.addingTimeInterval(100)
        let end = start.addingTimeInterval(200)

        let densified = UsageChartInteraction.densified(series: [
            .codex: [
                UsageChartCurvePoint(date: start, value: 10),
                UsageChartCurvePoint(date: end, value: 30),
            ],
            .claudeCode: [UsageChartCurvePoint(date: middle, value: 20)],
        ])

        // Swift Charts stacks by matching x values, so an agent that was idle in
        // a bucket must still carry a zero there instead of being absent.
        let codex = try #require(densified[.codex])
        let claude = try #require(densified[.claudeCode])
        #expect(codex.map(\.date) == [start, middle, end])
        #expect(claude.map(\.date) == [start, middle, end])
        #expect(codex.map(\.value) == [10, 0, 30])
        #expect(claude.map(\.value) == [0, 20, 0])
    }

    @Test func chartCurveSamplingPreservesAnchorsAndMonotonicBounds() throws {
        let start = Date(timeIntervalSince1970: 1_000)
        let points = [
            UsageChartCurvePoint(date: start, value: 10),
            UsageChartCurvePoint(date: start.addingTimeInterval(10), value: 30),
            UsageChartCurvePoint(date: start.addingTimeInterval(20), value: 20),
        ]

        let samples = UsageChartCurve.samples(points: points, subdivisions: 4)

        #expect(samples.count == 9)
        #expect(samples[0] == points[0])
        #expect(samples[4] == points[1])
        #expect(samples[8] == points[2])
        #expect(samples[0...4].allSatisfy { (10...30).contains($0.value) })
        #expect(samples[4...8].allSatisfy { (20...30).contains($0.value) })
    }

    @Test func chartYDomainLeavesHeadroomAboveRenderedCurve() {
        let start = Date(timeIntervalSince1970: 1_000)
        let curves: [UsageAgent: [UsageChartCurvePoint]] = [
            .codex: [UsageChartCurvePoint(date: start, value: 200)],
            .claudeCode: [UsageChartCurvePoint(date: start, value: 80)],
        ]

        #expect(UsageChartCurve.yDomainMaximum(curves: curves) == 250)
        #expect(UsageChartCurve.yDomainMaximum(curves: [:]) == 1)
    }

    @Test func chartSelectionLandsOnASampleTheCurveActuallyDrew() throws {
        let start = Date(timeIntervalSince1970: 1_000)
        let curve = UsageChartCurve.samples(
            points: [
                UsageChartCurvePoint(date: start, value: 0),
                UsageChartCurvePoint(date: start.addingTimeInterval(10), value: 40),
                UsageChartCurvePoint(date: start.addingTimeInterval(20), value: 10),
            ],
            subdivisions: 4
        )

        // The callout reports a value the chart plotted, so selection must
        // resolve to a rendered sample rather than to an interpolated point
        // between two of them.
        let selected = try #require(
            UsageChartInteraction.nearestDate(to: start.addingTimeInterval(6.25), in: curve.map(\.date))
        )
        #expect(curve.contains { $0.date == selected })
        #expect(abs(selected.timeIntervalSince(start) - 5) < 0.001)
    }

    @Test func chartDensifyPreservesSeriesThatAlreadyShareAGrid() throws {
        let start = Date(timeIntervalSince1970: 1_000)
        let end = start.addingTimeInterval(60)
        let series: [UsageAgent: [UsageChartCurvePoint]] = [
            .codex: [
                UsageChartCurvePoint(date: start, value: 1),
                UsageChartCurvePoint(date: end, value: 2),
            ],
            .claudeCode: [
                UsageChartCurvePoint(date: start, value: 3),
                UsageChartCurvePoint(date: end, value: 4),
            ],
        ]

        #expect(UsageChartInteraction.densified(series: series) == series)
        #expect(UsageChartInteraction.densified(series: [:]).isEmpty)
    }
}
