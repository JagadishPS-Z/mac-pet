import Foundation

public enum CalendarEventMerger {
    /// Merges Apple Calendar and Google Calendar events into a sorted list,
    /// deduplicating identical events (matching normalized title + start time within 60s)
    /// while preserving whichever entry has richer metadata (such as a video meeting link).
    public static func merge(
        appleEvents: [CalendarEventItem],
        googleEvents: [CalendarEventItem]
    ) -> [CalendarEventItem] {
        var combined: [CalendarEventItem] = appleEvents

        for gEvent in googleEvents {
            let normTitle = normalize(gEvent.title)
            if let existingIdx = combined.firstIndex(where: { existing in
                normalize(existing.title) == normTitle &&
                abs(existing.startDate.timeIntervalSince(gEvent.startDate)) <= 60
            }) {
                let existing = combined[existingIdx]
                // Prefer the copy with a meeting link; if both or neither have one, keep the one with notes/location
                let gScore = metadataScore(gEvent)
                let eScore = metadataScore(existing)
                if gScore > eScore {
                    combined[existingIdx] = gEvent
                }
            } else {
                combined.append(gEvent)
            }
        }

        return combined.sorted { $0.startDate < $1.startDate }
    }

    private static func normalize(_ title: String) -> String {
        title
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    }

    private static func metadataScore(_ event: CalendarEventItem) -> Int {
        var score = 0
        if event.meetingInfo != nil { score += 10 }
        if let loc = event.location, !loc.isEmpty { score += 2 }
        if let notes = event.notes, !notes.isEmpty { score += 2 }
        if event.eventURL != nil { score += 3 }
        return score
    }
}
