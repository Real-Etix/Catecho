import Foundation

@main struct WindowTests {
    static func main() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func event(_ age: Double, _ input: Int64) -> CodexUsageEvent {
            CodexUsageEvent(id: String(age), sessionID: "fixture", recordedAt: now.addingTimeInterval(-age), usage: CodexTokenUsage(input: input, cachedInput: input / 2, output: input / 10, reasoning: input / 20))
        }
        let events = [event(0, 100), event(1, 200), event(59.99, 300), event(60, 400), event(3599, 500), event(3600, 600), event(-1, 700)]
        let total = CodexUsageWindow.second.total(events, now: now)
        precondition(total.total == 660 && total.cachedInput == 300 && total.reasoning == 30, "Exclude exact lower boundary and future events; subsets are not added")
        precondition(CodexUsageWindow.minute.total(events, now: now) == total)
        precondition(CodexUsageWindow.hour.total(events, now: now).total == 1650)
        print("PASS headline windows use (now - interval, now] without counting subsets twice")
        let seconds = CodexUsageWindow.second.bins(events, now: now)
        precondition(seconds.count == 60 && seconds[59] == 110 && seconds[58] == 220 && seconds[0] == 330 && seconds.reduce(0, +) == 660)
        let minutes = CodexUsageWindow.minute.bins(events, now: now)
        precondition(minutes.count == 60 && minutes[59] == 660 && minutes[58] == 440 && minutes[0] == 550)
        let hours = CodexUsageWindow.hour.bins(events, now: now)
        precondition(hours.count == 24 && hours[23] == 1650 && hours[22] == 660)
        print("PASS rolling chart bins preserve actual burst timestamps and zero activity")
        precondition(CodexUsageWindow.second.total(events, now: now.addingTimeInterval(61)).total == 0)
        print("PASS idle headline decays to zero without new records")
        precondition(CodexUsageWindow.lifetime.total(events, now: now).total == 2310)
        precondition(CodexUsageWindow.lifetime.bins(events, now: now) == hours)
        print("PASS lifetime selection counts all supplied past events and keeps its chart explicitly recent")

        let mixed = CodexTokenUsage(input: 1_000, cachedInput: 750, output: 200, reasoning: 100)
        precondition(mixed.uncachedInput == 250 && mixed.cacheHitRate == 0.75)
        precondition(mixed.total == 1_200 && mixed.cachedInput! + mixed.uncachedInput! == mixed.input)
        print("PASS cache breakdown partitions input without subtracting or double-counting cached tokens")
        let uncached = CodexTokenUsage(input: 500, cachedInput: 0, output: 100, reasoning: 0)
        let cached = CodexTokenUsage(input: 500, cachedInput: 500, output: 100, reasoning: 0)
        precondition(uncached.uncachedInput == 500 && uncached.cacheHitRate == 0)
        precondition(cached.uncachedInput == 0 && cached.cacheHitRate == 1)
        print("PASS no-cache and all-cache input report zero and one hundred percent")
        let noInput = CodexTokenUsage(input: 0, cachedInput: 0, output: 100, reasoning: 50)
        precondition(noInput.uncachedInput == 0 && noInput.cacheHitRate == nil && noInput.total == 100)
        let expired = CodexUsageWindow.minute.total(events, now: now.addingTimeInterval(61))
        precondition(expired.uncachedInput == 0 && expired.cacheHitRate == nil)
        print("PASS zero input and expired activity leave cache-hit rate unavailable rather than claiming zero percent")
        let weighted = [
            CodexUsageEvent(id: "cached", sessionID: "fixture", recordedAt: now, usage: cached),
            CodexUsageEvent(id: "mixed", sessionID: "fixture", recordedAt: now, usage: mixed)
        ]
        let combined = CodexUsageWindow.minute.total(weighted, now: now)
        precondition(combined.input == 1_500 && combined.cachedInput == 1_250 && combined.uncachedInput == 250)
        precondition(abs(combined.cacheHitRate! - 5.0 / 6.0) < 0.000_001)
        print("PASS aggregate cache-hit rate is weighted by input tokens, not averaged across records")
        let large = CodexTokenUsage(input: Int64.max / 2, cachedInput: Int64.max / 4, output: 0, reasoning: 0)
        precondition(large.uncachedInput == large.input - large.cachedInput! && large.cacheHitRate == 0.5)
        print("PASS large recorded counts calculate the rate without integer multiplication overflow")
    }
}
