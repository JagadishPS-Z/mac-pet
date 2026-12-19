import Foundation

public enum MeetingLinkParser {
    private static let patterns: [(provider: String, regex: String)] = [
        ("Google Meet", #"https?://meet\.google\.com/[a-zA-Z0-9\-]+"#),
        ("Zoom", #"https?://(?:[a-zA-Z0-9\-]+\.)?zoom\.us/(?:j|my|w)/[a-zA-Z0-9\?\=\&\-\._]+"#),
        ("Teams", #"https?://teams\.(?:microsoft|live)\.com/l/meetup-join/[^\s<>"]+"#),
        ("Webex", #"https?://(?:[a-zA-Z0-9\-]+\.)?webex\.com/(?:meet|join)/[^\s<>"]+"#),
        ("Slack Huddle", #"https?://app\.slack\.com/huddle/[^\s<>"]+"#),
        ("Whereby", #"https?://whereby\.com/[^\s<>"]+"#),
        ("FaceTime", #"https?://facetime\.apple\.com/join[^\s<>"]+"#),
        ("Discord", #"https?://(?:discord\.gg|discord\.com/events)/[^\s<>"]+"#)
    ]

    public static func extract(
        eventURL: URL?,
        location: String?,
        notes: String?
    ) -> MeetingInfo? {
        var candidates: [String] = []
        if let eventURL { candidates.append(eventURL.absoluteString) }
        if let location, !location.isEmpty { candidates.append(location) }
        if let notes, !notes.isEmpty { candidates.append(notes) }

        for candidate in candidates {
            if let match = findFirst(in: candidate) {
                return match
            }
        }
        return nil
    }

    public static func findFirst(in text: String) -> MeetingInfo? {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        for entry in patterns {
            guard let regex = try? NSRegularExpression(pattern: entry.regex, options: [.caseInsensitive]),
                  let match = regex.firstMatch(in: text, options: [], range: range),
                  let swiftRange = Range(match.range, in: text) else {
                continue
            }
            var rawURL = String(text[swiftRange])
            while let last = rawURL.last, ".,);]}>\"'".contains(last) {
                rawURL.removeLast()
            }
            if let url = URL(string: rawURL) {
                return MeetingInfo(providerName: entry.provider, url: url)
            }
        }
        return nil
    }
}
