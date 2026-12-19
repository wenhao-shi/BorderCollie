import Foundation

public enum UsageTimingQuality: String, Codable, Sendable {
    case exact
    case inferred
}

enum UsageTimingError: Error, Equatable, Sendable {
    case invalidInterval(start: Int64, end: Int64)
}

struct UsageActiveTurn: Equatable, Sendable, Identifiable {
    let id: String
    let agent: UsageAgent
    let sessionKey: String
    let pricingAuthority: PricingAuthority
    let rawModelID: String
    let canonicalModelID: String?
    let startedAtMilliseconds: Int64
    let endedAtMilliseconds: Int64
    let timingQuality: UsageTimingQuality
    let sourceKey: String
    let sourceID: String
    let importerVersion: Int

    var startedAt: Date {
        Date(timeIntervalSince1970: TimeInterval(startedAtMilliseconds) / 1_000)
    }

    var endedAt: Date {
        Date(timeIntervalSince1970: TimeInterval(endedAtMilliseconds) / 1_000)
    }

    var durationMilliseconds: Int64 {
        endedAtMilliseconds - startedAtMilliseconds
    }

    static func normalized(
        agent: UsageAgent,
        sessionKey: String,
        pricingAuthority: PricingAuthority,
        rawModelID: String,
        canonicalModelID: String?,
        startedAtMilliseconds: Int64,
        endedAtMilliseconds: Int64,
        timingQuality: UsageTimingQuality,
        sourceKey: String,
        sourceID: String,
        importerVersion: Int
    ) throws -> UsageActiveTurn {
        guard endedAtMilliseconds >= startedAtMilliseconds else {
            throw UsageTimingError.invalidInterval(start: startedAtMilliseconds, end: endedAtMilliseconds)
        }
        return UsageActiveTurn(
            id: "\(agent.rawValue):\(sourceID)",
            agent: agent,
            sessionKey: sessionKey,
            pricingAuthority: pricingAuthority,
            rawModelID: rawModelID,
            canonicalModelID: canonicalModelID,
            startedAtMilliseconds: startedAtMilliseconds,
            endedAtMilliseconds: endedAtMilliseconds,
            timingQuality: timingQuality,
            sourceKey: sourceKey,
            sourceID: sourceID,
            importerVersion: importerVersion
        )
    }
}

public struct EvaluationRun: Equatable, Sendable, Identifiable {
    public let id: String
    public let name: String
    let startedAtMilliseconds: Int64
    let endedAtMilliseconds: Int64?
    let createdAtMilliseconds: Int64

    public var isActive: Bool { endedAtMilliseconds == nil }

    public var startedAt: Date {
        Date(timeIntervalSince1970: TimeInterval(startedAtMilliseconds) / 1_000)
    }

    public var endedAt: Date? {
        endedAtMilliseconds.map { Date(timeIntervalSince1970: TimeInterval($0) / 1_000) }
    }

    public func elapsedMilliseconds(at date: Date) -> Int64 {
        max(UsageEpoch.milliseconds(date) - startedAtMilliseconds, 0)
    }

    public func interval(endingAt fallbackEnd: Date = Date()) -> DateInterval? {
        let end = endedAt ?? fallbackEnd
        guard end >= startedAt else { return nil }
        return DateInterval(start: startedAt, end: end)
    }
}

public struct EvaluationSessionSummary: Equatable, Sendable, Identifiable {
    public var id: String { sessionKey }

    public let sessionKey: String
    public let agent: UsageAgent
    let startedAtMilliseconds: Int64
    let endedAtMilliseconds: Int64
    public let eventCount: Int
    public let activeTurnCount: Int
    public let modelIDs: [String]

    public var startedAt: Date {
        Date(timeIntervalSince1970: TimeInterval(startedAtMilliseconds) / 1_000)
    }

    public var endedAt: Date {
        Date(timeIntervalSince1970: TimeInterval(endedAtMilliseconds) / 1_000)
    }
}

public struct EvaluationTurnBreakdown: Equatable, Sendable, Identifiable {
    public let id: String
    public let agent: UsageAgent
    public let sessionKey: String
    public let modelID: String
    public let startedAtMilliseconds: Int64
    public let endedAtMilliseconds: Int64
    public let durationMilliseconds: Int64
    public let timingQuality: UsageTimingQuality
}

public struct EvaluationModelBreakdown: Equatable, Sendable, Identifiable {
    public var id: String { "\(agent.rawValue):\(modelID)" }

    public let agent: UsageAgent
    public let modelID: String
    public let activeTimeMilliseconds: Int64
    public let inputTokens: Int64
    public let cacheWriteTokens: Int64
    public let cacheReadTokens: Int64
    public let outputTokens: Int64
    public let reasoningOutputTokens: Int64
    public let totalTokens: Int64
    public let estimatedCostNanodollars: Int64
    public let completeEvents: Int
    public let pricedEvents: Int
}

public struct EvaluationTimingSummary: Equatable, Sendable {
    public let additiveAgentTimeMilliseconds: Int64
    public let effectiveWallTimeMilliseconds: Int64
    public let humanIdleTimeMilliseconds: Int64
    public let exactTurns: Int
    public let inferredTurns: Int
}

public struct UsageEvaluationReport: Equatable, Sendable {
    public let run: EvaluationRun
    public let availableSessions: [EvaluationSessionSummary]
    public let selectedSessionKeys: Set<String>
    public let inputTokens: Int64
    public let cacheWriteTokens: Int64
    public let cacheReadTokens: Int64
    public let outputTokens: Int64
    public let reasoningOutputTokens: Int64
    public let totalTokens: Int64
    public let estimatedCostNanodollars: Int64
    public let inputCacheHitRate: Double?
    public let outputShare: Double?
    public let models: [EvaluationModelBreakdown]
    public let turns: [EvaluationTurnBreakdown]
    public let timing: EvaluationTimingSummary
    public let coverage: UsageCoverage
}
