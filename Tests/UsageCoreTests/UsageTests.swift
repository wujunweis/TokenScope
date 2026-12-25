import XCTest
@testable import UsageCore

final class UsageTests: XCTestCase {
    let stamp = "2025-04-01T08:00:00Z"

    func read(_ source: Source, _ objects: [Object]) throws -> [Sample] {
        let decoder = UsageDecoder(source: source, fileID: "fixture")
        for object in objects {
            decoder.lines += 1
            try decoder.consume(JSONSerialization.data(withJSONObject: object))
        }
        decoder.finish()
        return Array(decoder.rows.values)
    }

    func testModernCodexIgnoresRepeatedEventsAndReasoningSubset() throws {
        let counters = ["input_tokens": 600, "cached_input_tokens": 450, "output_tokens": 60, "reasoning_output_tokens": 20]
        let event: Object = ["type":"token_usage_record", "timestamp":stamp,
                             "payload":["response_id":"response", "model":"sample", "usage":counters]]
        let shadow: Object = ["type":"event_msg","timestamp":stamp,
                              "payload":["type":"token_count","info":["total_token_usage":counters]]]
        let rows = try read(.codex, [event, shadow, event])
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.amount.total, 660)
        XCTAssertEqual(rows.first?.amount.cached, 450)
    }

    func testLegacyAndResumedCodex() throws {
        func record(_ n: Int, _ last: Int) -> Object {
            ["type":"event_msg","timestamp":stamp,
             "payload":["type":"token_count","info":["total_token_usage":["input_tokens":n],
                                                    "last_token_usage":["input_tokens":last]]]]
        }
        let rows = try read(.codex, [record(2300,100), record(2300,100), record(2410,110)])
        XCTAssertEqual(rows.reduce(0) { $0 + $1.amount.input }, 210)
    }

    func testClaudeDeduplicatesMessageBlocksAndIncludesCacheOnce() throws {
        let e: Object = ["type":"assistant","timestamp":stamp,
                         "message":["id":"message","usage":["input_tokens":40,"cache_read_input_tokens":120,
                                                          "cache_creation_input_tokens":60,"output_tokens":30]]]
        let rows = try read(.claude, [e,e])
        XCTAssertEqual(rows.count,1)
        XCTAssertEqual(rows[0].amount,Amount(input:220,output:30,cached:120))
    }

    func testVSCodeLastPatchWins() throws {
        let events: [Object] = [
            ["kind":0,"v":["requests":[["requestId":"abc","timestamp":1743500000000]]]],
            ["kind":1,"k":["requests",0,"promptTokens"],"v":10],
            ["kind":1,"k":["requests",0,"promptTokens"],"v":30],
            ["kind":1,"k":["requests",0,"completionTokens"],"v":5]]
        let r = try read(.vscode, events)
        XCTAssertEqual(r.count,1)
        XCTAssertEqual(r[0].amount.total,35)
    }

    func testUndatedRowsAndCalendarBoundary() throws {
        let m = try read(.kiro, [["promptTokens":50,"generatedTokens":4]])
        let a = try read(.antigravity, [["created_at":stamp, "step_index":1, "input_tokens":20,
                                         "cache_read_tokens":80,"output_tokens":7]])
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let date = try XCTUnwrap(a.first?.date)
        let snap = Snapshot(samples:m + a,health:[],timestamp:date)
        let all = Summary(snap,period:.all,now:date,calendar:calendar)
        XCTAssertEqual(all.undated,54)
        XCTAssertEqual(all.total.total,161)
        XCTAssertEqual(Summary(snap,period:.today,now:date,calendar:calendar).total.total,107)
        XCTAssertEqual(Summary(snap,period:.today,now:date.addingTimeInterval(86400),calendar:calendar).total.total,0)
    }

    func testCodeBuddy() {
        let decoder = UsageDecoder(source:.codebuddy,fileID:"log")
        let line = #"2025-04-01 10:11:12.123 [info] notifyStepEnd, step: 1, requestId: abc, messageId: def, usage: {"inputTokens":12,"outputTokens":15,"cacheTokens":3}, lastTokens: 27"#
        decoder.consume(Data(line.utf8))
        decoder.consume(Data(line.utf8))
        XCTAssertEqual(decoder.rows.count,1)
        XCTAssertEqual(decoder.rows.values.first?.amount.total,27)
    }

    func testRescanAndCachePrivacy() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let index = UsageIndex(home:home)
        let log = home.appendingPathComponent("Library/Application Support/TokenScope/Imports/fixture.jsonl")
        let row = #"{"app":"Example","timestamp":"2025-04-01T08:00:00Z","id":"one","input_tokens":300,"output_tokens":30,"prompt":"private-marker"}"#
        try (row + "\n").write(to:log,atomically:true,encoding:.utf8)
        XCTAssertEqual(index.scan().samples.first?.amount.total,330)
        XCTAssertEqual(index.scan().samples.count,1)
        try (row + "\n" + row + "\n" + row.replacingOccurrences(of:"one",with:"two") + "\n{").write(to:log,atomically:true,encoding:.utf8)
        let changed = index.scan()
        XCTAssertEqual(changed.samples.count,2)
        XCTAssertEqual(changed.health.first { $0.source == .imported }?.failed,1)
        let reloaded = UsageIndex(home:home).scan()
        XCTAssertEqual(reloaded.samples.count,2)
        let cache = home.appendingPathComponent("Library/Caches/TokenScope/v1")
        let file = try XCTUnwrap(FileManager.default.contentsOfDirectory(at:cache,includingPropertiesForKeys:nil).first)
        let contents = try String(contentsOf:file,encoding:.utf8)
        XCTAssertFalse(contents.contains("private-marker"))
        XCTAssertFalse(contents.contains(home.path))
        try FileManager.default.removeItem(at:log)
        XCTAssertTrue(index.scan().samples.isEmpty)
    }
}
