import XCTest
@testable import UsageCore

final class PriceTests: XCTestCase {
    func testEstimatedValuesAndUnknownUsage() throws {
        let now = Date(timeIntervalSince1970: 1735725600)
        let input = Amount(input: 1_000_000, output: 100_000, cached: 900_000)
        let rows = [
            Sample(key: "a", date: now, app: "A", model: "gpt-6.3-astra", amount: input),
            Sample(key: "b", date: now, app: "A", model: "openai/gpt-6.2-sol", amount: input),
            Sample(key: "c", date: now, app: "A", model: "Unspecified", amount: Amount(input: 50)),
            Sample(key: "d", date: nil, app: "B", model: "unknown", amount: Amount(output: 9)),
            Sample(key: "e", date: now.addingTimeInterval(100), app: "C", model: "gpt-5.5", amount: input)
        ]
        let snapshot = Snapshot(samples: rows, health: [], timestamp: now)
        let today = Summary(snapshot, period: .today, now: now)
        XCTAssertEqual(try XCTUnwrap(today.modelValues["gpt-6.3-astra"]).usd, 5.16, accuracy: 0.000001)
        XCTAssertEqual(today.value.usd, 6.45, accuracy: 0.000001)
        XCTAssertEqual(today.value.priced, 2_200_000)
        XCTAssertEqual(today.value.unpriced, 50)
        XCTAssertEqual(today.binValues.map(\.usd).reduce(0, +), today.value.usd, accuracy: 0.000001)
        XCTAssertEqual(today.binValues.count, today.bins.count)
        XCTAssertNil(today.appValues["B"])
        XCTAssertNil(today.appValues["C"])
        XCTAssertTrue(today.csv.contains("6.45000000,50"))
        let all = Summary(snapshot, period: .all, now: now)
        XCTAssertEqual(all.value.unpriced, 59)
        XCTAssertEqual(all.appValues["B"]?.priced, 0)
        XCTAssertTrue(all.csv.contains(",9,,9"))
        XCTAssertNil(TokenRate.lookup("gpt-6.3-astra-private"))
    }

    func testCacheCreationUsesSeparateRates() throws {
        let usage: Object = ["input_tokens": 100_000, "output_tokens": 10_000, "cache_read_input_tokens": 500_000,
            "cache_creation_input_tokens": 300_000,
            "cache_creation": ["ephemeral_1h_input_tokens": 100_000, "ephemeral_5m_input_tokens": 200_000]]
        let decoder = UsageDecoder(source: .claude, fileID: "test")
        let msg: Object = ["type": "assistant", "timestamp": "2025-04-01T08:00:00Z",
                           "message": ["model": "claude-opus-5-5", "usage": usage, "id": "msg"]]
        decoder.consume(try JSONSerialization.data(withJSONObject: msg))
        let sample = try XCTUnwrap(decoder.rows.values.first)
        XCTAssertEqual(sample.amount.total, 910_000)
        XCTAssertEqual(TokenValue(sample).usd, 2.50, accuracy: 0.000001)
    }
}
