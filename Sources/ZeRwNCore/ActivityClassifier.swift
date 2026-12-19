import Foundation

public struct ActivityClassifier: Sendable {
    private static let defaultDeepWork: [String] = [
        "com.apple.dt.xcode",
        "com.microsoft.vscode",
        "com.todesktop.230313mzl4w4u92", // Cursor
        "com.exafunction.windsurf",
        "com.jetbrains",
        "com.sublimetext",
        "com.googlecode.iterm2",
        "com.apple.terminal",
        "dev.warp.warp-stable",
        "net.kovidgoyal.kitty",
        "com.github.wez.wezterm",
        "com.figma.desktop",
        "com.linear",
        "md.obsidian",
        "notion.id",
        "com.apple.iwork.pages",
        "com.apple.iwork.numbers",
        "com.apple.iwork.keynote",
        "com.postmanlabs.mac",
        "com.apple.dt.instruments",
        "com.docker.docker",
        "com.culturedcode.thingsmac",
        "com.apple.reminders",
        "com.apple.notes",
        "xcode",
        "visual studio code",
        "terminal",
        "iterm",
        "cursor",
        "warp",
        "obsidian",
        "figma",
        "intellij",
        "pycharm",
        "webstorm",
        "neovim"
    ]

    private static let defaultCommunication: [String] = [
        "com.tinyspeck.slackmacgap",
        "com.microsoft.teams",
        "com.hnc.discord",
        "us.zoom.xos",
        "com.apple.mail",
        "com.readdle.smartemail",
        "com.superhuman.electron",
        "com.apple.ichat",
        "com.apple.mobilephone",
        "com.apple.facetime",
        "net.whatsapp.whatsapp",
        "ru.keepcoder.telegram",
        "org.whispersystems.signal-desktop",
        "com.loom.desktop",
        "com.apple.ical",
        "slack",
        "discord",
        "zoom",
        "teams",
        "mail",
        "messages",
        "whatsapp",
        "telegram",
        "calendar"
    ]

    private static let defaultEntertainment: [String] = [
        "com.spotify.client",
        "com.apple.music",
        "com.apple.tv",
        "com.valvesoftware.steam",
        "com.netflix",
        "com.twitch",
        "com.reddit",
        "spotify",
        "netflix",
        "twitch",
        "steam",
        "disney+",
        "prime video"
    ]

    private static let defaultBrowsing: [String] = [
        "com.apple.safari",
        "com.google.chrome",
        "company.thebrowser.browser", // Arc
        "org.mozilla.firefox",
        "com.brave.browser",
        "com.microsoft.edgemac",
        "com.operasoftware.opera",
        "safari",
        "chrome",
        "arc",
        "firefox",
        "brave"
    ]

    private static let entertainmentWindowKeywords: [String] = [
        "youtube", "netflix", "twitch", "reddit", "x.com", "twitter", "instagram",
        "tiktok", "facebook", "reels", "shorts", "disney+", "hulu", "prime video",
        "9gag", "imgur"
    ]

    private static let deepWorkWindowKeywords: [String] = [
        "github", "gitlab", "pull request", "stackoverflow", "stack overflow",
        "developer.apple", "documentation", "docs.", "localhost", "127.0.0.1",
        "figma", "linear", "jira", "confluence", "notion", "mdn", "arxiv", "jupyter"
    ]

    public static func isExcluded(
        bundleID: String,
        appName: String,
        windowTitle: String?,
        excludedPatterns: [String]
    ) -> Bool {
        let lowerBundle = bundleID.lowercased()
        let lowerName = appName.lowercased()
        let lowerTitle = (windowTitle ?? "").lowercased()

        // Always ignore ZeRwN itself
        if lowerBundle.contains("com.zerwn.desktoppet") || lowerName == "zerwn" {
            return true
        }

        for rawPattern in excludedPatterns {
            let pattern = rawPattern.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !pattern.isEmpty else { continue }
            if lowerBundle.contains(pattern) || lowerName.contains(pattern) || (!lowerTitle.isEmpty && lowerTitle.contains(pattern)) {
                return true
            }
        }
        return false
    }

    public static func classify(
        bundleID: String,
        appName: String,
        windowTitle: String?,
        customRules: [ClassificationRule]
    ) -> ActivityCategory {
        let lowerBundle = bundleID.lowercased()
        let lowerName = appName.lowercased()
        let lowerTitle = (windowTitle ?? "").lowercased()

        // 1. User custom rules always win (checked against window title, bundle ID, app name)
        for rule in customRules {
            let pattern = rule.pattern.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !pattern.isEmpty else { continue }
            if (!lowerTitle.isEmpty && lowerTitle.contains(pattern))
                || lowerBundle.contains(pattern)
                || lowerName.contains(pattern) {
                return rule.category
            }
        }

        // 2. If it's a browser and window title is available, refine by tab keywords
        let isBrowser = defaultBrowsing.contains { lowerBundle.contains($0) || lowerName.contains($0) }
        if isBrowser && !lowerTitle.isEmpty {
            if entertainmentWindowKeywords.contains(where: { lowerTitle.contains($0) }) {
                return .entertainment
            }
            if deepWorkWindowKeywords.contains(where: { lowerTitle.contains($0) }) {
                return .deepWork
            }
        }

        // 3. Built-in app classification
        if defaultDeepWork.contains(where: { lowerBundle.contains($0) || lowerName.contains($0) }) {
            return .deepWork
        }
        if defaultCommunication.contains(where: { lowerBundle.contains($0) || lowerName.contains($0) }) {
            return .communication
        }
        if defaultEntertainment.contains(where: { lowerBundle.contains($0) || lowerName.contains($0) }) {
            return .entertainment
        }
        if isBrowser {
            return .browsing
        }

        return .neutral
    }

    /// Returns a privacy-safe short tag (never the full window title) if needed for local categorization debugging.
    public static func sanitizedDomainTag(from windowTitle: String?) -> String? {
        guard let title = windowTitle?.lowercased(), !title.isEmpty else { return nil }
        let knownTags = entertainmentWindowKeywords + deepWorkWindowKeywords
        return knownTags.first { title.contains($0) }
    }
}
