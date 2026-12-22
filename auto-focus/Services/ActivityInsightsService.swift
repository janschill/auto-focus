import Foundation

struct DisruptionSummary {
    let totalSwitches: Int
    let distractors: [Distractor]
}

/// An app or website the user switched to when leaving a focus context.
struct Distractor {
    let name: String
    /// Bundle identifier for app distractors; nil for websites.
    let bundleIdentifier: String?
    let count: Int
}

struct HourlyDisruptionData: Identifiable {
    let id = UUID()
    let bucket: Int
    let label: String
    let switches: Int
}

struct ActivityInsightsService {
    /// Events with which the user left a focus context, in the order of the given events.
    static func disruptionEvents(
        events: [AppEvent],
        focusBundleIDs: Set<String>,
        focusDomains: [FocusURL]
    ) -> [AppEvent] {
        let matcher = FocusEventMatcher(context: FocusContext(bundleIDs: focusBundleIDs, urls: focusDomains), events: events)
        var disruptions: [AppEvent] = []
        var previousIsFocus = false
        for event in events {
            let isFocus = matcher.contains(event)
            if previousIsFocus && !isFocus {
                disruptions.append(event)
            }
            previousIsFocus = isFocus
        }
        return disruptions
    }

    static func calculateDisruptions(
        events: [AppEvent],
        focusBundleIDs: Set<String>,
        focusDomains: [FocusURL]
    ) -> DisruptionSummary {
        summarize(disruptionEvents(events: events, focusBundleIDs: focusBundleIDs, focusDomains: focusDomains))
    }

    /// Total and per-distractor counts of the given disruption events.
    static func summarize(_ disruptions: [AppEvent]) -> DisruptionSummary {
        var distractorCounts: [String: Int] = [:]
        var distractorBundleIDs: [String: String] = [:]

        for event in disruptions {
            let name = distractorName(for: event)
            distractorCounts[name, default: 0] += 1
            if event.domain == nil {
                distractorBundleIDs[name] = event.bundleIdentifier
            }
        }

        let sorted = distractorCounts
            .map { Distractor(name: $0.key, bundleIdentifier: distractorBundleIDs[$0.key], count: $0.value) }
            .sorted { $0.count > $1.count }

        return DisruptionSummary(totalSwitches: disruptions.count, distractors: sorted)
    }

    /// Buckets the given disruption events by hour of day.
    static func hourlyDisruptions(_ disruptions: [AppEvent]) -> [HourlyDisruptionData] {
        let calendar = Calendar.current
        var buckets = Array(repeating: 0, count: 24)
        for event in disruptions {
            buckets[calendar.component(.hour, from: event.timestamp)] += 1
        }

        return (0..<24).map { hour in
            HourlyDisruptionData(bucket: hour, label: String(format: "%02d", hour), switches: buckets[hour])
        }
    }

    /// Buckets the given disruption events by day of the week starting at `weekStart`.
    static func dailyDisruptions(_ disruptions: [AppEvent], weekStart: Date) -> [HourlyDisruptionData] {
        let calendar = Calendar.current
        let firstDay = calendar.startOfDay(for: weekStart)
        var buckets = Array(repeating: 0, count: 7)
        for event in disruptions {
            let dayStart = calendar.startOfDay(for: event.timestamp)
            let dayOffset = calendar.dateComponents([.day], from: firstDay, to: dayStart).day ?? 0
            if buckets.indices.contains(dayOffset) {
                buckets[dayOffset] += 1
            }
        }

        return (0..<7).map { offset in
            let date = calendar.date(byAdding: .day, value: offset, to: weekStart)!
            let weekday = calendar.component(.weekday, from: date)
            let symbol = String(calendar.shortWeekdaySymbols[weekday - 1].prefix(3))
            return HourlyDisruptionData(bucket: offset, label: symbol, switches: buckets[offset])
        }
    }

    private static func distractorName(for event: AppEvent) -> String {
        if let domain = event.domain {
            return domain
        }
        return BundleNameMapper.displayName(bundleIdentifier: event.bundleIdentifier, appName: event.appName)
    }
}
