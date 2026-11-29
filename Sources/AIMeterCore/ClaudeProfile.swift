import Foundation

/// Reads a Claude account's plan from Anthropic's profile endpoint, the one Claude Code
/// itself uses. Claude Code's stored login also names the plan, but it rewrites those
/// fields only on some token refreshes, so after an upgrade it can name the old plan for hours.
enum ClaudeProfile {
    /// How long a looked-up plan is trusted. Plans change rarely, and the usage refresh
    /// runs every few minutes, so this keeps the extra call to about one an hour.
    static let lifetime: TimeInterval = 3600

    /// The plan's name, or nil when the response names no plan Claude Code knows.
    static func planName(_ data: Data) -> String? {
        struct Response: Decodable {
            struct Organization: Decodable {
                var organization_type: String?
                var rate_limit_tier: String?
            }
            var organization: Organization?
        }
        guard let organization = try? JSONDecoder().decode(Response.self, from: data).organization,
              let type = organization.organization_type, type.hasPrefix("claude_") else { return nil }
        // `claude_max` names the same plan as a stored login's `max`.
        return ClaudePlan.name(
            subscriptionType: String(type.dropFirst("claude_".count)),
            rateLimitTier: organization.rate_limit_tier
        )
    }

    static func fetch(_ token: String) async throws(ProviderError) -> String? {
        planName(try await HTTP.get(
            URL(string: "https://api.anthropic.com/api/oauth/profile")!,
            headers: ["Authorization": "Bearer \(token)"]
        ))
    }
}

/// Names a plan the way Anthropic sells it now. Max 20x was renamed Ultra in late
/// October 2026 and Max 5x became plain Max, but Claude Code still stores `max` for
/// both, and the profile endpoint says `claude_max` for both. The rate-limit tier tells them apart.
enum ClaudePlan {
    static func name(subscriptionType: String?, rateLimitTier: String?) -> String? {
        if subscriptionType == "ultra" || rateLimitTier?.contains("max_20x") == true { return "Ultra" }
        return subscriptionType?.capitalized
    }
}

/// The plan each account's profile last reported, kept for `ClaudeProfile.lifetime`.
/// A failed lookup is kept too, so an endpoint that refuses a token isn't asked again
/// on every refresh. Callers fall back to the stored login's plan when this returns nil.
actor ClaudePlanCache {
    static let shared = ClaudePlanCache()

    private struct Entry {
        var plan: String?
        var checkedAt: Date
    }

    private var entries: [UUID: Entry] = [:]
    private let lookup: @Sendable (String) async -> String?

    init(lookup: @escaping @Sendable (String) async -> String? = { try? await ClaudeProfile.fetch($0) }) {
        self.lookup = lookup
    }

    func plan(for account: UUID, token: String, now: Date = .now) async -> String? {
        if let entry = entries[account], now.timeIntervalSince(entry.checkedAt) < ClaudeProfile.lifetime {
            return entry.plan
        }
        let plan = await lookup(token)
        entries[account] = Entry(plan: plan, checkedAt: now)
        return plan
    }
}
