import AppKit
import CryptoKit
import Foundation
import Network
import Observation
import ZeRwNCore

public struct GoogleCalendarOption: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let colorHex: String?
    public let isPrimary: Bool
}

private struct GoogleOAuthTokens: Codable, Sendable {
    var accessToken: String
    var refreshToken: String?
    var expiresAt: Date
    var accountEmail: String?
}

@Observable
@MainActor
public final class GoogleCalendarService {
    public static let icsURLsKeychainAccount = "google_calendar_ics_urls"
    public static let oauthTokensKeychainAccount = "google_oauth_tokens"
    public static let oauthClientSecretKeychainAccount = "google_oauth_client_secret"

    public private(set) var events: [CalendarEventItem] = []
    public private(set) var availableCalendars: [GoogleCalendarOption] = []
    public private(set) var lastSyncDate: Date?
    public private(set) var lastError: String?
    public private(set) var isSignedInOAuth: Bool = false
    public private(set) var signedInEmail: String?
    public private(set) var isAuthorizing: Bool = false

    private var activeListener: NWListener?

    public init() {
        refreshOAuthStatus()
    }

    public func refreshOAuthStatus() {
        if let tokens = loadTokens() {
            isSignedInOAuth = true
            signedInEmail = tokens.accountEmail
        } else {
            isSignedInOAuth = false
            signedInEmail = nil
        }
    }

    // MARK: - Keychain Helpers for iCal URLs

    public func savedICSURLs() -> [String] {
        guard let raw = KeychainHelper.readAPIKey(account: Self.icsURLsKeychainAccount) else {
            return []
        }
        return raw
            .split(whereSeparator: { $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    @discardableResult
    public func saveICSURLs(_ urls: [String]) -> Bool {
        let cleaned = urls
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if cleaned.isEmpty {
            return KeychainHelper.deleteAPIKey(account: Self.icsURLsKeychainAccount)
        }
        return KeychainHelper.saveAPIKey(cleaned.joined(separator: "\n"), account: Self.icsURLsKeychainAccount)
    }

    // MARK: - Sync Entry Point

    public func sync(
        mode: GoogleCalendarSyncMode,
        oauthClientID: String,
        selectedCalendarIDs: [String]
    ) async {
        lastError = nil
        let now = Date()
        let windowStart = now.addingTimeInterval(-3600)
        let windowEnd = Calendar.current.date(byAdding: .hour, value: 36, to: now) ?? now.addingTimeInterval(36 * 3600)

        switch mode {
        case .disabled:
            events = []
            lastSyncDate = now
        case .icalURL:
            await syncFromICSFeeds(windowStart: windowStart, windowEnd: windowEnd)
        case .oauthAPI:
            await syncFromOAuthAPI(
                clientID: oauthClientID,
                selectedCalendarIDs: selectedCalendarIDs,
                windowStart: windowStart,
                windowEnd: windowEnd
            )
        }
    }

    // MARK: - Private iCal (.ics) Sync

    private func syncFromICSFeeds(windowStart: Date, windowEnd: Date) async {
        let urlStrings = savedICSURLs()
        guard !urlStrings.isEmpty else {
            events = []
            lastError = "No Google Calendar iCal (.ics) URL configured yet."
            return
        }

        var merged: [CalendarEventItem] = []
        var errors: [String] = []

        for (index, rawURL) in urlStrings.enumerated() {
            guard let url = URL(string: rawURL),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "https" || scheme == "http" else {
                errors.append("Feed #\(index + 1) has an invalid URL.")
                continue
            }

            do {
                let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                    errors.append("Feed #\(index + 1) failed to fetch.")
                    continue
                }
                guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                    errors.append("Feed #\(index + 1) wasn't valid text.")
                    continue
                }
                let parsed = ICSParser.parseEvents(
                    from: text,
                    calendarID: "google-ics-\(index)",
                    calendarTitle: urlStrings.count > 1 ? "Google #\(index + 1)" : "Google Calendar",
                    windowStart: windowStart,
                    windowEnd: windowEnd,
                    source: .google
                )
                merged.append(contentsOf: parsed)
            } catch {
                errors.append("Feed #\(index + 1): \(error.localizedDescription)")
            }
        }

        events = merged.sorted { $0.startDate < $1.startDate }
        lastSyncDate = Date()
        if !errors.isEmpty {
            lastError = errors.joined(separator: " ")
        }
    }

    // MARK: - Google Calendar REST API v3 + OAuth 2.0 PKCE

    public func signInWithGoogleOAuth(clientID: String, clientSecret: String?) async {
        let trimmedClientID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedClientID.isEmpty else {
            lastError = "Enter your Google OAuth Desktop Client ID first."
            return
        }
        if let clientSecret, !clientSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            _ = KeychainHelper.saveAPIKey(clientSecret, account: Self.oauthClientSecretKeychainAccount)
        }

        isAuthorizing = true
        lastError = nil
        defer { isAuthorizing = false }

        do {
            let verifier = Self.generateCodeVerifier()
            let challenge = Self.codeChallenge(for: verifier)
            let state = UUID().uuidString

            let (port, codeTask) = try startLoopbackServer(expectedState: state)
            let redirectURI = "http://127.0.0.1:\(port)/oauth2callback"

            var components = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
            components.queryItems = [
                URLQueryItem(name: "client_id", value: trimmedClientID),
                URLQueryItem(name: "redirect_uri", value: redirectURI),
                URLQueryItem(name: "response_type", value: "code"),
                URLQueryItem(name: "scope", value: "https://www.googleapis.com/auth/calendar.readonly openid email"),
                URLQueryItem(name: "code_challenge", value: challenge),
                URLQueryItem(name: "code_challenge_method", value: "S256"),
                URLQueryItem(name: "access_type", value: "offline"),
                URLQueryItem(name: "prompt", value: "consent"),
                URLQueryItem(name: "state", value: state)
            ]

            guard let authURL = components.url else {
                throw URLError(.badURL)
            }

            NSWorkspace.shared.open(authURL)

            let code = try await codeTask.value
            activeListener?.cancel()
            activeListener = nil

            let savedSecret = KeychainHelper.readAPIKey(account: Self.oauthClientSecretKeychainAccount)
            var tokens = try await exchangeCodeForTokens(
                code: code,
                clientID: trimmedClientID,
                clientSecret: savedSecret,
                redirectURI: redirectURI,
                verifier: verifier
            )
            tokens.accountEmail = await fetchUserEmail(accessToken: tokens.accessToken)
            saveTokens(tokens)
            refreshOAuthStatus()
        } catch {
            activeListener?.cancel()
            activeListener = nil
            lastError = "Google sign-in failed: \(error.localizedDescription)"
        }
    }

    public func signOutOAuth() {
        KeychainHelper.deleteAPIKey(account: Self.oauthTokensKeychainAccount)
        isSignedInOAuth = false
        signedInEmail = nil
        availableCalendars = []
        events = []
    }

    private func syncFromOAuthAPI(
        clientID: String,
        selectedCalendarIDs: [String],
        windowStart: Date,
        windowEnd: Date
    ) async {
        guard var tokens = loadTokens() else {
            events = []
            lastError = "Sign in to Google Calendar in Settings to sync via API."
            return
        }

        if tokens.expiresAt <= Date().addingTimeInterval(60) {
            guard let refreshToken = tokens.refreshToken, !clientID.isEmpty else {
                lastError = "Google session expired. Please sign in again."
                return
            }
            do {
                let secret = KeychainHelper.readAPIKey(account: Self.oauthClientSecretKeychainAccount)
                let refreshed = try await refreshAccessToken(refreshToken: refreshToken, clientID: clientID, clientSecret: secret)
                tokens.accessToken = refreshed.accessToken
                tokens.expiresAt = refreshed.expiresAt
                saveTokens(tokens)
            } catch {
                lastError = "Token refresh failed: \(error.localizedDescription)"
                return
            }
        }

        do {
            let calendars = try await fetchCalendarList(accessToken: tokens.accessToken)
            availableCalendars = calendars

            let targets: [GoogleCalendarOption]
            if selectedCalendarIDs.isEmpty {
                targets = calendars.filter { $0.isPrimary }.isEmpty ? calendars : calendars.filter { $0.isPrimary }
            } else {
                let filtered = calendars.filter { selectedCalendarIDs.contains($0.id) }
                targets = filtered.isEmpty ? calendars.filter { $0.isPrimary } : filtered
            }

            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime]
            let timeMin = iso.string(from: windowStart)
            let timeMax = iso.string(from: windowEnd)

            var allEvents: [CalendarEventItem] = []
            for cal in targets {
                let fetched = try await fetchEventsForCalendar(
                    calendar: cal,
                    accessToken: tokens.accessToken,
                    timeMin: timeMin,
                    timeMax: timeMax
                )
                allEvents.append(contentsOf: fetched)
            }

            events = allEvents.sorted { $0.startDate < $1.startDate }
            lastSyncDate = Date()
        } catch {
            lastError = "Google Calendar sync error: \(error.localizedDescription)"
        }
    }

    private func fetchCalendarList(accessToken: String) async throws -> [GoogleCalendarOption] {
        let url = URL(string: "https://www.googleapis.com/calendar/v3/users/me/calendarList")!
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let items = json?["items"] as? [[String: Any]] ?? []
        return items.compactMap { item in
            guard let id = item["id"] as? String else { return nil }
            let summary = (item["summaryOverride"] as? String) ?? (item["summary"] as? String) ?? id
            let color = item["backgroundColor"] as? String
            let primary = (item["primary"] as? Bool) ?? false
            return GoogleCalendarOption(id: id, title: summary, colorHex: color, isPrimary: primary)
        }.sorted { lhs, rhs in
            if lhs.isPrimary != rhs.isPrimary { return lhs.isPrimary }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
    }

    private func fetchEventsForCalendar(
        calendar: GoogleCalendarOption,
        accessToken: String,
        timeMin: String,
        timeMax: String
    ) async throws -> [CalendarEventItem] {
        let encodedID = calendar.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? calendar.id
        var components = URLComponents(string: "https://www.googleapis.com/calendar/v3/calendars/\(encodedID)/events")!
        components.queryItems = [
            URLQueryItem(name: "timeMin", value: timeMin),
            URLQueryItem(name: "timeMax", value: timeMax),
            URLQueryItem(name: "singleEvents", value: "true"),
            URLQueryItem(name: "orderBy", value: "startTime"),
            URLQueryItem(name: "maxResults", value: "50")
        ]
        var request = URLRequest(url: components.url!, timeoutInterval: 12)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let items = json?["items"] as? [[String: Any]] ?? []

        let isoFull = ISO8601DateFormatter()
        isoFull.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoBasic = ISO8601DateFormatter()
        isoBasic.formatOptions = [.withInternetDateTime]
        let dayFmt = DateFormatter()
        dayFmt.locale = Locale(identifier: "en_US_POSIX")
        dayFmt.dateFormat = "yyyy-MM-dd"

        return items.compactMap { item in
            if (item["status"] as? String) == "cancelled" { return nil }
            guard let id = item["id"] as? String,
                  let startObj = item["start"] as? [String: Any],
                  let endObj = item["end"] as? [String: Any] else { return nil }

            let isAllDay = startObj["date"] != nil
            let startDate: Date?
            let endDate: Date?

            if isAllDay {
                startDate = (startObj["date"] as? String).flatMap { dayFmt.date(from: $0) }
                endDate = (endObj["date"] as? String).flatMap { dayFmt.date(from: $0) }
            } else {
                let sStr = startObj["dateTime"] as? String ?? ""
                let eStr = endObj["dateTime"] as? String ?? ""
                startDate = isoFull.date(from: sStr) ?? isoBasic.date(from: sStr)
                endDate = isoFull.date(from: eStr) ?? isoBasic.date(from: eStr)
            }
            guard let startDate, let endDate else { return nil }

            let title = (item["summary"] as? String) ?? "Untitled Event"
            let location = item["location"] as? String
            let description = item["description"] as? String
            let htmlLink = (item["htmlLink"] as? String).flatMap { URL(string: $0) }
            let hangoutURL = (item["hangoutLink"] as? String).flatMap { URL(string: $0) }

            let meeting = hangoutURL.map { MeetingInfo(providerName: "Google Meet", url: $0) }
                ?? MeetingLinkParser.extract(eventURL: nil, location: location, notes: description)

            return CalendarEventItem(
                id: "gapi-\(calendar.id)-\(id)",
                title: title,
                startDate: startDate,
                endDate: endDate,
                isAllDay: isAllDay,
                calendarID: calendar.id,
                calendarTitle: calendar.title,
                calendarColorHex: calendar.colorHex ?? "#4285F4",
                location: location,
                notes: description,
                eventURL: htmlLink,
                meetingInfo: meeting,
                source: .google
            )
        }
    }

    private func exchangeCodeForTokens(
        code: String,
        clientID: String,
        clientSecret: String?,
        redirectURI: String,
        verifier: String
    ) async throws -> GoogleOAuthTokens {
        var params: [String: String] = [
            "client_id": clientID,
            "code": code,
            "code_verifier": verifier,
            "grant_type": "authorization_code",
            "redirect_uri": redirectURI
        ]
        if let clientSecret, !clientSecret.isEmpty {
            params["client_secret"] = clientSecret
        }
        return try await postTokenRequest(params: params, existingRefreshToken: nil)
    }

    private func refreshAccessToken(
        refreshToken: String,
        clientID: String,
        clientSecret: String?
    ) async throws -> GoogleOAuthTokens {
        var params: [String: String] = [
            "client_id": clientID,
            "refresh_token": refreshToken,
            "grant_type": "refresh_token"
        ]
        if let clientSecret, !clientSecret.isEmpty {
            params["client_secret"] = clientSecret
        }
        return try await postTokenRequest(params: params, existingRefreshToken: refreshToken)
    }

    private func postTokenRequest(params: [String: String], existingRefreshToken: String?) async throws -> GoogleOAuthTokens {
        let url = URL(string: "https://oauth2.googleapis.com/token")!
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=")
        let body = params.map { k, v in
            "\(k)=\(v.addingPercentEncoding(withAllowedCharacters: allowed) ?? v)"
        }.joined(separator: "&")
        request.httpBody = body.data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.userAuthenticationRequired)
        }
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let access = json?["access_token"] as? String else {
            throw URLError(.cannotParseResponse)
        }
        let expiresIn = (json?["expires_in"] as? Double) ?? 3600
        let refresh = (json?["refresh_token"] as? String) ?? existingRefreshToken
        return GoogleOAuthTokens(
            accessToken: access,
            refreshToken: refresh,
            expiresAt: Date().addingTimeInterval(expiresIn),
            accountEmail: nil
        )
    }

    private func fetchUserEmail(accessToken: String) async -> String? {
        guard let url = URL(string: "https://www.googleapis.com/oauth2/v3/userinfo") else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return json["email"] as? String
    }

    private func saveTokens(_ tokens: GoogleOAuthTokens) {
        guard let data = try? JSONEncoder().encode(tokens),
              let str = String(data: data, encoding: .utf8) else { return }
        _ = KeychainHelper.saveAPIKey(str, account: Self.oauthTokensKeychainAccount)
    }

    private func loadTokens() -> GoogleOAuthTokens? {
        guard let str = KeychainHelper.readAPIKey(account: Self.oauthTokensKeychainAccount),
              let data = str.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(GoogleOAuthTokens.self, from: data)
    }

    // MARK: - Loopback OAuth Listener

    private final class OAuthCodeBox: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<String, Error>?
        private var pendingResult: Result<String, Error>?
        private var portValue: UInt16 = 0

        func setPort(_ port: UInt16) {
            lock.lock()
            portValue = port
            lock.unlock()
        }

        func port() -> UInt16 {
            lock.lock()
            defer { lock.unlock() }
            return portValue
        }

        func setContinuation(_ cont: CheckedContinuation<String, Error>) {
            lock.lock()
            if let pending = pendingResult {
                pendingResult = nil
                lock.unlock()
                cont.resume(with: pending)
            } else {
                continuation = cont
                lock.unlock()
            }
        }

        func finish(_ result: Result<String, Error>) {
            lock.lock()
            if let cont = continuation {
                continuation = nil
                lock.unlock()
                cont.resume(with: result)
            } else {
                pendingResult = result
                lock.unlock()
            }
        }
    }

    private func startLoopbackServer(expectedState: String) throws -> (port: UInt16, task: Task<String, Error>) {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: .any)
        let listener = try NWListener(using: params)
        self.activeListener = listener

        let box = OAuthCodeBox()

        let codeTask = Task<String, Error> {
            try await withCheckedThrowingContinuation { cont in
                box.setContinuation(cont)
            }
        }

        listener.newConnectionHandler = { connection in
            connection.start(queue: .global(qos: .userInitiated))
            connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, _, _ in
                guard let data, let reqText = String(data: data, encoding: .utf8) else {
                    connection.cancel()
                    return
                }
                let firstLine = reqText.split(separator: "\r\n").first ?? ""
                let parts = firstLine.split(separator: " ")
                let path = parts.count >= 2 ? String(parts[1]) : "/"
                let comps = URLComponents(string: "http://127.0.0.1\(path)")
                let code = comps?.queryItems?.first(where: { $0.name == "code" })?.value
                let state = comps?.queryItems?.first(where: { $0.name == "state" })?.value

                let html: String
                if let code, state == expectedState {
                    html = "<html><body style='font-family:system-ui;text-align:center;padding:60px'><h2>ZeRwN Connected!</h2><p>Google Calendar is linked. You can close this tab.</p></body></html>"
                    box.finish(.success(code))
                } else {
                    html = "<html><body style='font-family:system-ui;text-align:center;padding:60px'><h2>Authorization Failed</h2><p>Please try again in ZeRwN Settings.</p></body></html>"
                    box.finish(.failure(URLError(.userAuthenticationRequired)))
                }

                let response = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(html.utf8.count)\r\nConnection: close\r\n\r\n\(html)"
                connection.send(content: response.data(using: .utf8), completion: .contentProcessed { _ in
                    connection.cancel()
                })
            }
        }

        let semaphore = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready:
                box.setPort(listener.port?.rawValue ?? 0)
                semaphore.signal()
            case .failed:
                semaphore.signal()
            default:
                break
            }
        }
        listener.start(queue: .global(qos: .userInitiated))
        _ = semaphore.wait(timeout: .now() + 2.0)

        let assignedPort = box.port()
        guard assignedPort > 0 else {
            listener.cancel()
            throw URLError(.cannotOpenFile)
        }
        return (assignedPort, codeTask)
    }

    private static func generateCodeVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func codeChallenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return Data(digest).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
