import Foundation

/// Fetches consumer Google AI (Gemini) quota from the Antigravity CLI (`agy usage --json`).
public struct GeminiProvider: Sendable {
    public init() {}

    public func fetch(_ account: Account, secrets: any SecretStore) async throws(ProviderError) -> Reading {
        guard let path = await AntigravityCLI.shared.path() else {
            throw .cliNotFound("Antigravity CLI")
        }
        let data: Data
        do {
            data = try await Subprocess.run(
                path,
                ["usage", "--json"],
                environment: AntigravityCLI.environment,
                timeout: 30,
                onTimeout: .terminate
            )
        } catch let failure as Subprocess.Failure {
            throw Self.classifyError(stdout: failure.stdout, stderr: failure.stderr, timedOut: failure.timedOut)
        } catch {
            throw .network("Couldn't run Antigravity CLI")
        }
        guard let reading = Self.parse(data) else { throw .unexpectedResponse }
        return reading
    }

    static func parse(_ data: Data) -> Reading? {
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else { return nil }
        if let status = response.status, status != "SUCCESS" { return nil }
        guard let groups = response.command?.data?.groups else { return nil }

        // Track only Google's Gemini model pool; third-party model groups are ignored for now.
        let geminiGroup = groups.first { group in
            group.buckets?.contains { $0.id?.lowercased().hasPrefix("gemini-") == true } == true
        } ?? groups.first { group in
            group.name?.localizedCaseInsensitiveContains("gemini") == true
        }

        let buckets = geminiGroup?.buckets ?? []
        let session = buckets.first { $0.window == "5h" || $0.id == "gemini-5h" }
            .flatMap { $0.tank(.session, title: "Session", duration: 5 * 3600) }
        let weekly = buckets.first { $0.window == "weekly" || $0.id == "gemini-weekly" }
            .flatMap { $0.tank(.weekly, title: "Weekly", duration: 7 * 86400) }

        var reading = Reading(tanks: [session, weekly].compactMap(\.self))
        // Free and Google AI Plus plans have a weekly limit without a 5-hour session window.
        if weekly != nil, session == nil {
            reading.absentTanks = [.session]
        }
        return reading
    }

    static func classifyError(stdout: Data, stderr: Data, timedOut: Bool) -> ProviderError {
        if timedOut { return .network("Antigravity CLI timed out") }
        let text = (String(decoding: stderr, as: UTF8.self) + "\n" + String(decoding: stdout, as: UTF8.self))
            .lowercased()
        if text.contains("sign in") || text.contains("logged out") || text.contains("not logged in") {
            return .notSignedIn
        }
        if text.contains("expired") || text.contains("unauthenticated") {
            return .sessionExpired
        }
        if text.contains("api key") {
            return .network("Unavailable with an API key")
        }
        if text.contains("rate limit") || text.contains("429") || text.contains("resource exhausted") {
            return .rateLimited
        }
        return .network("Couldn't read Antigravity usage")
    }

    /// Unused 100% buckets may omit `reset_time` or report the Unix epoch (`1970-01-01T00:00:00Z`).
    /// Ignore placeholder epoch dates so full tanks don't claim to be resetting.
    static func parseResetTime(_ string: String?) -> Date? {
        guard let string, let date = Timestamp.parse(string), date.timeIntervalSince1970 > 86_400 else {
            return nil
        }
        return date
    }

    // MARK: Wire format

    private struct Bucket: Decodable {
        var id: String?
        var window: String?
        var remaining_fraction: Double?
        var reset_time: String?

        func tank(_ kind: Tank.Kind, title: String, duration: TimeInterval) -> Tank? {
            guard let remaining = remaining_fraction else { return nil }
            return Tank(
                kind: kind,
                title: title,
                used: 1 - remaining,
                resetsAt: GeminiProvider.parseResetTime(reset_time),
                duration: duration
            )
        }
    }

    private struct Group: Decodable {
        var name: String?
        var buckets: [Bucket]?
    }

    private struct Response: Decodable {
        struct Command: Decodable {
            struct Payload: Decodable {
                var groups: [Group]?
            }
            var data: Payload?
        }
        var status: String?
        var command: Command?
    }
}

/// Locates the `agy` CLI executable so Finder-launched builds can invoke it without a login shell's `PATH`.
public actor AntigravityCLI {
    public static let shared = AntigravityCLI()

    private var cachedURL: URL?

    public func path() async -> String? {
        if let cachedURL, FileManager.default.isExecutableFile(atPath: cachedURL.path) {
            return cachedURL.path
        }
        cachedURL = await Self.locate()
        return cachedURL?.path
    }

    static var environment: [String: String] {
        var environment = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path(percentEncoded: false)
        environment["HOME"] = home
        environment["USER"] = NSUserName()
        environment["LOGNAME"] = NSUserName()
        environment["PATH"] = [
            "\(home)/.local/bin",
            "/opt/homebrew/bin",
            "/usr/local/bin",
            environment["PATH"] ?? "/usr/bin:/bin",
        ].joined(separator: ":")
        return environment
    }

    private static func locate() async -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let candidates = [
            home.appending(path: ".local/bin/agy"),
            URL(fileURLWithPath: "/opt/homebrew/bin/agy"),
            URL(fileURLWithPath: "/usr/local/bin/agy"),
        ]
        if let found = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0.path) }) {
            return found
        }
        guard let output = try? await Subprocess.run("/bin/zsh", ["-lc", "command -v agy"], timeout: 10) else {
            return nil
        }
        let path = String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return path.hasPrefix("/") && FileManager.default.isExecutableFile(atPath: path)
            ? URL(fileURLWithPath: path) : nil
    }
}
