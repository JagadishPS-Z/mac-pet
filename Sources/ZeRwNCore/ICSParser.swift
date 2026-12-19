import Foundation

/// Lightweight RFC 5545 iCalendar (.ics) parser tailored for Google Calendar secret feeds.
/// Handles line unfolding, escaped characters, UTC/TZID/floating dates, all-day events,
/// cancelled event filtering, basic DAILY/WEEKLY RRULE expansion, and meeting link extraction.
public enum ICSParser {
    public static func parseEvents(
        from icsText: String,
        calendarID: String,
        calendarTitle: String,
        windowStart: Date,
        windowEnd: Date,
        source: CalendarSource = .google
    ) -> [CalendarEventItem] {
        let unfoldedLines = unfoldLines(icsText)
        var detectedCalendarName = calendarTitle
        var inEvent = false
        var props: [(name: String, params: [String: String], value: String)] = []
        var results: [CalendarEventItem] = []

        for line in unfoldedLines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }

            let upper = trimmed.uppercased()
            if upper == "BEGIN:VEVENT" {
                inEvent = true
                props.removeAll(keepingCapacity: true)
                continue
            }
            if upper == "END:VEVENT" {
                if inEvent {
                    let expanded = buildEvents(
                        from: props,
                        calendarID: calendarID,
                        calendarTitle: detectedCalendarName,
                        windowStart: windowStart,
                        windowEnd: windowEnd,
                        source: source
                    )
                    results.append(contentsOf: expanded)
                }
                inEvent = false
                props.removeAll(keepingCapacity: true)
                continue
            }

            if let parsed = parsePropertyLine(trimmed) {
                if !inEvent && parsed.name == "X-WR-CALNAME" && !parsed.value.isEmpty {
                    detectedCalendarName = unescape(parsed.value)
                } else if inEvent {
                    props.append(parsed)
                }
            }
        }

        return results.sorted { $0.startDate < $1.startDate }
    }

    public static func unfoldLines(_ text: String) -> [String] {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var unfolded: [String] = []
        for rawLine in normalized.split(separator: "\n", omittingEmptySubsequences: false) {
            if let first = rawLine.first, first == " " || first == "\t", !unfolded.isEmpty {
                unfolded[unfolded.count - 1].append(String(rawLine.dropFirst()))
            } else {
                unfolded.append(String(rawLine))
            }
        }
        return unfolded
    }

    private static func parsePropertyLine(_ line: String) -> (name: String, params: [String: String], value: String)? {
        guard let colonIdx = line.firstIndex(of: ":") else { return nil }
        let left = String(line[..<colonIdx])
        let value = String(line[line.index(after: colonIdx)...])

        let segments = left.split(separator: ";").map(String.init)
        guard let rawName = segments.first else { return nil }
        var params: [String: String] = [:]
        for seg in segments.dropFirst() {
            if let eqIdx = seg.firstIndex(of: "=") {
                let k = seg[..<eqIdx].uppercased()
                let v = seg[seg.index(after: eqIdx)...].trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                params[k] = v
            }
        }
        return (rawName.uppercased(), params, value)
    }

    private static func unescape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\n", with: "\n")
            .replacingOccurrences(of: "\\N", with: "\n")
            .replacingOccurrences(of: "\\,", with: ",")
            .replacingOccurrences(of: "\\;", with: ";")
            .replacingOccurrences(of: "\\\\", with: "\\")
    }

    private static func buildEvents(
        from props: [(name: String, params: [String: String], value: String)],
        calendarID: String,
        calendarTitle: String,
        windowStart: Date,
        windowEnd: Date,
        source: CalendarSource
    ) -> [CalendarEventItem] {
        var uid = UUID().uuidString
        var title = "Untitled Event"
        var location: String?
        var notes: String?
        var url: URL?
        var status: String?
        var rrule: String?
        var startProp: (params: [String: String], value: String)?
        var endProp: (params: [String: String], value: String)?

        for prop in props {
            switch prop.name {
            case "UID": uid = prop.value.trimmingCharacters(in: .whitespacesAndNewlines)
            case "SUMMARY": title = unescape(prop.value)
            case "LOCATION": location = unescape(prop.value)
            case "DESCRIPTION": notes = unescape(prop.value)
            case "URL": url = URL(string: prop.value.trimmingCharacters(in: .whitespacesAndNewlines))
            case "STATUS": status = prop.value.uppercased()
            case "RRULE": rrule = prop.value
            case "DTSTART": startProp = (prop.params, prop.value)
            case "DTEND": endProp = (prop.params, prop.value)
            default: break
            }
        }

        if status == "CANCELLED" { return [] }
        guard let startProp,
              let parsedStart = parseDate(value: startProp.value, params: startProp.params) else {
            return []
        }

        let isAllDay = parsedStart.isAllDay
        let startDate = parsedStart.date
        let endDate: Date
        if let endProp, let parsedEnd = parseDate(value: endProp.value, params: endProp.params) {
            endDate = max(startDate, parsedEnd.date)
        } else {
            endDate = isAllDay
                ? Calendar.current.date(byAdding: .day, value: 1, to: startDate) ?? startDate.addingTimeInterval(86_400)
                : startDate.addingTimeInterval(3600)
        }
        let duration = endDate.timeIntervalSince(startDate)

        // Check for Google Conference URL inside description/location/url
        let meeting = MeetingLinkParser.extract(eventURL: url, location: location, notes: notes)

        if let rrule {
            let occurrences = expandOccurrences(
                startDate: startDate,
                duration: duration,
                rrule: rrule,
                windowStart: windowStart,
                windowEnd: windowEnd
            )
            return occurrences.enumerated().map { idx, occStart in
                CalendarEventItem(
                    id: "\(uid)#\(Int(occStart.timeIntervalSince1970))-\(idx)",
                    title: title,
                    startDate: occStart,
                    endDate: occStart.addingTimeInterval(duration),
                    isAllDay: isAllDay,
                    calendarID: calendarID,
                    calendarTitle: calendarTitle,
                    calendarColorHex: "#4285F4",
                    location: location,
                    notes: notes,
                    eventURL: url,
                    meetingInfo: meeting,
                    source: source
                )
            }
        }

        // Single event
        guard endDate >= windowStart && startDate <= windowEnd else {
            return []
        }

        return [
            CalendarEventItem(
                id: uid,
                title: title,
                startDate: startDate,
                endDate: endDate,
                isAllDay: isAllDay,
                calendarID: calendarID,
                calendarTitle: calendarTitle,
                calendarColorHex: "#4285F4",
                location: location,
                notes: notes,
                eventURL: url,
                meetingInfo: meeting,
                source: source
            )
        ]
    }

    private static func parseDate(value: String, params: [String: String]) -> (date: Date, isAllDay: Bool)? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let isAllDay = params["VALUE"]?.uppercased() == "DATE" || (trimmed.count == 8 && trimmed.allSatisfy(\.isNumber))

        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")

        if isAllDay {
            fmt.timeZone = Calendar.current.timeZone
            fmt.dateFormat = "yyyyMMdd"
            guard let date = fmt.date(from: String(trimmed.prefix(8))) else { return nil }
            return (date, true)
        }

        if trimmed.hasSuffix("Z") {
            fmt.timeZone = TimeZone(secondsFromGMT: 0)
            fmt.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
            if let date = fmt.date(from: trimmed) {
                return (date, false)
            }
            fmt.dateFormat = "yyyyMMdd'T'HHmm'Z'"
            if let date = fmt.date(from: trimmed) {
                return (date, false)
            }
            return nil
        }

        if let tzid = params["TZID"], let tz = TimeZone(identifier: tzid) {
            fmt.timeZone = tz
        } else {
            fmt.timeZone = Calendar.current.timeZone
        }
        fmt.dateFormat = "yyyyMMdd'T'HHmmss"
        if let date = fmt.date(from: trimmed) {
            return (date, false)
        }
        fmt.dateFormat = "yyyyMMdd'T'HHmm"
        if let date = fmt.date(from: trimmed) {
            return (date, false)
        }
        return nil
    }

    private static func expandOccurrences(
        startDate: Date,
        duration: TimeInterval,
        rrule: String,
        windowStart: Date,
        windowEnd: Date
    ) -> [Date] {
        var ruleMap: [String: String] = [:]
        for part in rrule.split(separator: ";") {
            let kv = part.split(separator: "=", maxSplits: 1)
            if kv.count == 2 {
                ruleMap[kv[0].uppercased()] = String(kv[1]).uppercased()
            }
        }

        guard let freq = ruleMap["FREQ"] else { return [] }
        let interval = max(1, Int(ruleMap["INTERVAL"] ?? "1") ?? 1)
        let countLimit = ruleMap["COUNT"].flatMap { Int($0) }
        let untilDate = ruleMap["UNTIL"].flatMap { parseDate(value: $0, params: [:])?.date }
        let byDaySet: Set<Int>? = ruleMap["BYDAY"].map { raw in
            Set(raw.split(separator: ",").compactMap { weekdayFromICS(String($0)) })
        }

        let calendar = Calendar.current
        var results: [Date] = []
        var cursor = startDate
        var producedCount = 0
        let maxIterations = 2500

        for _ in 0..<maxIterations {
            if let untilDate, cursor > untilDate { break }
            if cursor > windowEnd { break }

            let matchesByDay: Bool
            if let byDaySet, !byDaySet.isEmpty, freq == "WEEKLY" {
                matchesByDay = byDaySet.contains(calendar.component(.weekday, from: cursor))
            } else {
                matchesByDay = true
            }

            if matchesByDay {
                producedCount += 1
                if cursor.addingTimeInterval(duration) >= windowStart && cursor <= windowEnd {
                    results.append(cursor)
                }
                if let countLimit, producedCount >= countLimit { break }
            }

            let next: Date?
            switch freq {
            case "DAILY":
                next = calendar.date(byAdding: .day, value: interval, to: cursor)
            case "WEEKLY":
                if let byDaySet, !byDaySet.isEmpty {
                    // Advance one day at a time, skipping weeks when wrapping Sunday when interval > 1
                    let weekday = calendar.component(.weekday, from: cursor)
                    if weekday == 7 && interval > 1 {
                        next = calendar.date(byAdding: .day, value: 1 + (interval - 1) * 7, to: cursor)
                    } else {
                        next = calendar.date(byAdding: .day, value: 1, to: cursor)
                    }
                } else {
                    next = calendar.date(byAdding: .weekOfYear, value: interval, to: cursor)
                }
            case "MONTHLY":
                next = calendar.date(byAdding: .month, value: interval, to: cursor)
            case "YEARLY":
                next = calendar.date(byAdding: .year, value: interval, to: cursor)
            default:
                next = nil
            }

            guard let nextDate = next, nextDate > cursor else { break }
            cursor = nextDate
        }

        return results
    }

    private static func weekdayFromICS(_ token: String) -> Int? {
        let suffix = String(token.suffix(2)).uppercased()
        switch suffix {
        case "SU": return 1
        case "MO": return 2
        case "TU": return 3
        case "WE": return 4
        case "TH": return 5
        case "FR": return 6
        case "SA": return 7
        default: return nil
        }
    }
}
