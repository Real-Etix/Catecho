import Foundation

struct CodexSessionSummary: Identifiable, Sendable {
    let id: String
    let lastRecordedAt: Date
    let usage: CodexTokenUsage

    static func combinedUsage(_ sessions: [CodexSessionSummary]) -> CodexTokenUsage {
        sessions.reduce(.zero) { $0.adding($1.usage) }
    }

    static func filter(_ events: [CodexUsageEvent], sessionID: String?) -> [CodexUsageEvent] {
        guard let sessionID else { return events }
        return events.filter { $0.sessionID == sessionID }
    }
    static func summaries(_ events: [CodexUsageEvent], now: Date) -> [CodexSessionSummary] {
        var sessions: [String: CodexSessionSummary] = [:]
        for event in events where event.recordedAt >= now.addingTimeInterval(-86400) && event.recordedAt <= now {
            let old = sessions[event.sessionID]
            let usage = (old?.usage ?? .zero).adding(event.usage)
            sessions[event.sessionID] = CodexSessionSummary(id: event.sessionID, lastRecordedAt: max(old?.lastRecordedAt ?? .distantPast, event.recordedAt), usage: usage)
        }
        return sessions.values.sorted { $0.lastRecordedAt == $1.lastRecordedAt ? $0.id < $1.id : $0.lastRecordedAt > $1.lastRecordedAt }
    }
}
