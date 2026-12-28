import XCTest
@testable import SmoothCore

final class SmoothCoreTests: XCTestCase {
    func testSpringArrivesAndOvershoots() {
        let s = SmoothSpring(omega: 15.0, zeta: 0.7)
        var peak = 0.0
        for i in 0..<2000 {
            let x = s.sample(x0: 0, v0: 0, target: 1.0, t: Double(i) / 1000.0).position
            peak = max(peak, x)
        }
        XCTAssertLessThan(abs(peak - (1.0 + s.overshoot())), 0.002)
        let settled = s.sample(x0: 0, v0: 0, target: 1.0, t: 3.0).position
        XCTAssertLessThan(abs(settled - 1.0), 0.0005)
    }

    func testCalmMotionNeverOvershoots() {
        let calm = MotionTokens(style: .calm, speed: .normal, reduced: false)
        XCTAssertEqual(calm.panel?.overshoot(), 0.0)
        XCTAssertEqual(calm.emerge(near: 1.0)?.overshoot(), 0.0)
    }

    func testPaletteContrastAndAccentExtraction() {
        var px: [UInt8] = []
        for _ in 0..<300 { px.append(contentsOf: [0x80, 0x80, 0x80, 0xFF]) }
        for _ in 0..<200 { px.append(contentsOf: [0xD0, 0x50, 0x70, 0xFF]) }
        let extracted = SmoothColor.extractAccent(rgba: px)
        XCTAssertNotNil(extracted)

        for dark in [true, false] {
            let pal = SmoothPalette(dark: dark, accent: extracted ?? .defaultAccent, strength: 0.72)
            XCTAssertGreaterThan(pal.text.contrast(with: pal.solid), 7.0)
        }
    }

    func testAIUsageParsers() {
        let claudeJSON = #"{"rate_limits":{"five_hour":{"used_percentage":34,"resets_at":1000},"seven_day":{"used_percentage":58.5,"resets_at":2000}}}"#
        let claudePlan = AIUsageParser.parseClaudeStatusLine(claudeJSON, seen: 500)
        XCTAssertEqual(claudePlan?.id, "claude")
        XCTAssertEqual(claudePlan?.windows.count, 2)
        XCTAssertEqual(claudePlan?.windows.first?.used, 34)

        let codexJSONL = #"{"timestamp":100,"type":"event_msg","payload":{"type":"token_count","rate_limits":{"limit_id":"codex","primary":{"used_percent":46,"window_minutes":300,"resets_at":900}}}}"#
        let codexPlan = AIUsageParser.parseCodexSession(codexJSONL, fallbackSeen: 90)
        XCTAssertEqual(codexPlan?.id, "codex")
        XCTAssertEqual(codexPlan?.windows.first?.used, 46)

        let customJSON = #"{"name":"Budget","windows":[{"label":"Tokens","used":40,"of":200,"minutes":43200}]}"#
        let customPlans = AIUsageParser.parseCustom(customJSON, source: "local", seen: 100)
        XCTAssertEqual(customPlans.count, 1)
        XCTAssertEqual(customPlans.first?.windows.first?.used, 20.0)
    }

    func testOTPCodeFinder() {
        XCTAssertEqual(OTPCodeFinder.find(in: "Your login code is 482913"), "482913")
        XCTAssertEqual(OTPCodeFinder.find(in: "Use 482 913 as your verification code"), "482913")
        XCTAssertEqual(OTPCodeFinder.find(in: "Verification code: 7KQ2XM"), "7KQ2XM")
        XCTAssertNil(OTPCodeFinder.find(in: "Call us at 800-555-0199 today"))
    }

    func testQuickAddParser() {
        let ev = QuickAddParser.parse("Dentist tomorrow at 3pm")
        XCTAssertEqual(ev?.title, "Dentist")
        XCTAssertEqual(ev?.minutesFromMidnight, 15 * 60)
    }

    func testCalculator() {
        XCTAssertEqual(SmoothCalculator.evaluate("2*(3+4)").map(SmoothCalculator.format), "14")
        XCTAssertEqual(SmoothCalculator.evaluate("15% of 80").map(SmoothCalculator.format), "12")
        XCTAssertEqual(SmoothCalculator.evaluate("sqrt(144) + 5,000").map(SmoothCalculator.format), "5012")
        XCTAssertEqual(SmoothCalculator.evaluate("2^10").map(SmoothCalculator.format), "1024")
        XCTAssertNil(SmoothCalculator.evaluate("42"))
        XCTAssertNil(SmoothCalculator.evaluate("hello world"))
    }

    func testSearchRankingShortcutsAndCommands() {
        let vsc = SmoothSearch.score(query: "vsc", name: "Visual Studio Code")
        XCTAssertNotNil(vsc)
        let exact = SmoothSearch.score(query: "safari", name: "Safari") ?? 0
        let partial = SmoothSearch.score(query: "safari", name: "Safari Technology Preview") ?? 0
        XCTAssertGreaterThan(exact, partial)

        XCTAssertEqual(SmoothSearch.webShortcut(for: "yt lo fi")?.url, "https://www.youtube.com/results?search_query=lo%20fi")
        XCTAssertEqual(SmoothSearch.webShortcut(for: "gh smooth")?.name, "GitHub")
        XCTAssertEqual(SmoothSearch.detectURL(in: "github.com/IrfanNG/smooth"), "https://github.com/IrfanNG/smooth")
        XCTAssertNil(SmoothSearch.detectURL(in: "notes.txt"))
        XCTAssertEqual(SmoothSearch.parseCommand("timer 10"), .startTimer(minutes: 10, focus: false))
        XCTAssertEqual(SmoothSearch.parseCommand("focus 25"), .startTimer(minutes: 25, focus: true))
    }

    func testAntigravityGoogleAIProParser() {
        let agJSON = #"{"plan":"Google AI Pro","five_hour":{"used_percentage":35,"resets_at":10000},"seven_day":{"used_percentage":18,"resets_at":500000}}"#
        let plan = AIUsageParser.parseAntigravity(agJSON, seen: 500)
        XCTAssertEqual(plan?.id, "antigravity")
        XCTAssertEqual(plan?.maker, "Google AI Pro")
        XCTAssertEqual(plan?.windows.count, 2)
        XCTAssertEqual(plan?.windows.first?.used, 35)

        let modelJSON = #"{"plan":"Google AI Pro","models":[{"label":"Gemini Pro","remaining_fraction":0.72,"resets_at":20000}]}"#
        let mPlan = AIUsageParser.parseAntigravity(modelJSON, seen: 500)
        XCTAssertEqual(mPlan?.windows.first?.label, "Gemini Pro")
        XCTAssertLessThan(abs((mPlan?.windows.first?.used ?? 0) - 28.0), 0.01)

        XCTAssertEqual(AIUsageParser.turn(was: 85, is: 92), .nearlyOut)
        XCTAssertEqual(AIUsageParser.turn(was: 95, is: 10), .fresh)
    }

    func testRexTerminalParserAndAlerts() {
        let rexJSON = """
        {"sessions":[{"name":"smooth","windows":[{"blocks":[
          {"id":"blk-1","title":"claude-code","program":"claude","program_status":{"state":"working","message":"Building Phase 3"}},
          {"id":"blk-2","title":"swift test","program":"swift","program_status":{"state":"waiting","message":"Approve command"}}
        ]}]}]}
        """
        let blocks = RexParser.parseRexLsJSON(rexJSON, now: 1000)
        XCTAssertEqual(blocks.count, 2)
        XCTAssertEqual(blocks[0].phase, .working)
        XCTAssertEqual(blocks[1].phase, .needsInput)
        XCTAssertEqual(blocks[0].sessionName, "smooth")

        let next = [
            RexAgentBlock(id: "blk-1", title: "claude-code", phase: .done),
            RexAgentBlock(id: "blk-2", title: "swift test", phase: .needsInput)
        ]
        let alerts = RexParser.diffAlerts(previous: blocks, current: next, mode: .all)
        XCTAssertEqual(alerts.count, 1)
        XCTAssertEqual(alerts.first?.blockID, "blk-1")
        XCTAssertEqual(alerts.first?.phase, .done)

        // Real Rex CLI hosts + sessions + blocks JSON schema
        let hostsJSON = #"{"hosts":[{"host":{"label":"hermes@43.160.244.99"}}]}"#
        XCTAssertEqual(RexParser.parseHostsJSON(hostsJSON), ["hermes@43.160.244.99"])

        let sessJSON = #"{"sessions":[{"session_id":"session:1","label":"icy-marsh"}]}"#
        let blkJSON = #"{"blocks":[{"block_id":"block:1","label":"shell","flavor":"com.superlogical.terminal.shell","window_id":"window:1"}]}"#
        let realBlocks = RexParser.parseRexResources(sessionsJSON: sessJSON, windowsJSON: nil, blocksJSON: blkJSON, hostLabel: "This Mac")
        XCTAssertEqual(realBlocks.count, 1)
        XCTAssertEqual(realBlocks.first?.id, "block:1")
        XCTAssertEqual(realBlocks.first?.sessionName, "icy-marsh")
        XCTAssertEqual(realBlocks.first?.hostLabel, "This Mac")
    }

    func testReleaseVersionComparison() {
        XCTAssertTrue(SmoothReleaseParser.isNewer(candidate: "0.6.0-mac3", current: "0.6.0-mac2"))
        XCTAssertTrue(SmoothReleaseParser.isNewer(candidate: "0.7.0", current: "0.6.0-mac3"))
        XCTAssertFalse(SmoothReleaseParser.isNewer(candidate: "0.6.0-mac3", current: "0.6.0-mac3"))
    }
}
