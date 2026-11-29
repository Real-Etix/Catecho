import Foundation

struct CodexTokenUsage: Codable, Sendable, Equatable {
    let input: Int64
    let cachedInput: Int64?
    let output: Int64
    let reasoning: Int64
    static let zero = CodexTokenUsage(input: 0, cachedInput: 0, output: 0, reasoning: 0)

    init(input: Int64, cachedInput: Int64?, output: Int64, reasoning: Int64) {
        self.input = input
        self.cachedInput = input == 0 ? 0 : cachedInput
        self.output = output
        self.reasoning = reasoning
    }

    func adding(_ other: Self) -> Self {
        let add = CodexUsageWindow.add
        let cached = cachedInput.flatMap { lhs in other.cachedInput.map { add(lhs, $0) } }
        return Self(input: add(input, other.input), cachedInput: cached,
                    output: add(output, other.output), reasoning: add(reasoning, other.reasoning))
    }

    var total: Int64 { input + output }
    var uncachedInput: Int64? { cachedInput.map { input - $0 } }
    var cacheHitRate: Double? { input > 0 ? cachedInput.map { Double($0) / Double(input) } : nil }
}
struct CodexUsageEvent: Codable, Sendable, Equatable {
    let id: String
    let sessionID: String
    let recordedAt: Date
    let usage: CodexTokenUsage

    // Earlier keys embedded cumulative cached input between the raw input and output.
    static func canonicalID(_ id: String, session: String) -> String {
        let prefix = "legacy:" + session + ":"
        guard id.hasPrefix(prefix) else { return id }
        let fields = id.dropFirst(prefix.count).split(separator: ":", omittingEmptySubsequences: false)
        guard fields.count == 5, Double(fields[0]) != nil, fields.dropFirst().allSatisfy({ Int64($0) != nil }) else { return id }
        return prefix + [fields[0], fields[1], fields[3], fields[4]].joined(separator: ":")
    }

    func withCachedInput(_ count: Int64?) -> Self {
        Self(id: id, sessionID: sessionID, recordedAt: recordedAt,
             usage: CodexTokenUsage(input: usage.input, cachedInput: count, output: usage.output, reasoning: usage.reasoning))
    }
}
enum CodexUsageIssue: String, Codable, Sendable { case missingFolder, noLogs, unreadable }
struct CodexUsageSnapshot: Sendable {
    let events: [CodexUsageEvent]
    let checkedAt: Date
    let lastRecordedAt: Date?
    let isIndexing: Bool
    let filesScanned: Int
    let filesTotal: Int
    let issue: CodexUsageIssue?
    let warning: String?
    let bytesRead: Int
    var lifetimeSessions: [CodexSessionSummary]? = nil
}
