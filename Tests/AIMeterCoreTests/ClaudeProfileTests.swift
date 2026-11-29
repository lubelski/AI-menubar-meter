import Foundation
import Testing
@testable import AIMeterCore

@Suite("Claude plan from the profile endpoint")
struct ClaudeProfileTests {
    /// The fields Claude Code reads from `/api/oauth/profile`, with placeholder names.
    private func profile(type: String?, tier: String?) -> Data {
        var fields = #""uuid": "org-1", "name": "Example Org""#
        if let type { fields += #", "organization_type": "\#(type)""# }
        if let tier { fields += #", "rate_limit_tier": "\#(tier)""# }
        return Data(#"{"account": {"uuid": "acct-1", "email": "person@example.com"}, "organization": {\#(fields)}}"#.utf8)
    }

    @Test func max20xProfileIsUltra() {
        #expect(ClaudeProfile.planName(profile(type: "claude_max", tier: "default_claude_max_20x")) == "Ultra")
    }

    @Test func max5xProfileIsMax() {
        #expect(ClaudeProfile.planName(profile(type: "claude_max", tier: "default_claude_max_5x")) == "Max")
    }

    @Test func otherProfilesKeepTheirName() {
        #expect(ClaudeProfile.planName(profile(type: "claude_pro", tier: "default_claude_ai")) == "Pro")
        #expect(ClaudeProfile.planName(profile(type: "claude_team", tier: nil)) == "Team")
        #expect(ClaudeProfile.planName(profile(type: "claude_ultra", tier: nil)) == "Ultra")
    }

    @Test func profileWithoutAPlanNamesNone() {
        #expect(ClaudeProfile.planName(profile(type: nil, tier: nil)) == nil)
        #expect(ClaudeProfile.planName(profile(type: "api", tier: nil)) == nil)
        #expect(ClaudeProfile.planName(Data(#"{"account": {}}"#.utf8)) == nil)
        #expect(ClaudeProfile.planName(Data("not json".utf8)) == nil)
    }

    @Test func cacheAsksOncePerHourPerAccount() async {
        let calls = Counter()
        let cache = ClaudePlanCache { _ in await calls.increment(); return "Ultra" }
        let account = UUID(), other = UUID()
        let start = Date(timeIntervalSince1970: 1_800_000_000)

        #expect(await cache.plan(for: account, token: "t", now: start) == "Ultra")
        #expect(await cache.plan(for: account, token: "t", now: start.addingTimeInterval(3599)) == "Ultra")
        #expect(await calls.value == 1)

        _ = await cache.plan(for: other, token: "t", now: start)
        #expect(await calls.value == 2)

        _ = await cache.plan(for: account, token: "t", now: start.addingTimeInterval(3600))
        #expect(await calls.value == 3)
    }

    @Test func failedLookupIsKeptSoTheStoredPlanIsUsed() async {
        let calls = Counter()
        let cache = ClaudePlanCache { _ in await calls.increment(); return nil }
        let account = UUID(), now = Date(timeIntervalSince1970: 1_800_000_000)

        let stored = "Max"
        #expect(await cache.plan(for: account, token: "t", now: now) ?? stored == "Max")
        #expect(await cache.plan(for: account, token: "t", now: now.addingTimeInterval(60)) ?? stored == "Max")
        #expect(await calls.value == 1)
    }
}

private actor Counter {
    private(set) var value = 0
    func increment() { value += 1 }
}
