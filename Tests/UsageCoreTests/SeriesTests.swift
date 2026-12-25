import XCTest
@testable import UsageCore

final class SeriesTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_735_725_600) // 2025-01-01 10:00 UTC

    private func summarize(_ samples: [Sample], _ period: Period) -> Summary {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return Summary(Snapshot(samples: samples, health: [], timestamp: now),
                       period: period, now: now, calendar: calendar)
    }

    func testMetricScalesAndFutureHours() {
        let item = Sample(key: "one", date: now, app: "test", model: "demo",
                          amount: Amount(input: 90_000, output: 73, cached: 50_000))
        let today = summarize([item], .today)
        let output = Series(today, metric: .output, now: now)
        XCTAssertEqual(output.slots, 24)
        XCTAssertEqual(output.values.count, 11)
        XCTAssertEqual(output.peak, 10)
        XCTAssertEqual(output.values.last, 73)
        XCTAssertEqual(output.ceiling, 80)
        XCTAssertEqual(Series(today, metric: .total, now: now).values.last, 90_073)
        XCTAssertEqual(Series(today, metric: .cached, now: now).values.last, 50_000)
        XCTAssertEqual(Series(today, metric: .input, now: now).values.last, 90_000)
    }

    func testEmptyAndDenseAxes() {
        let empty = Series(summarize([], .all), metric: .total, now: now)
        XCTAssertNil(empty.peak)
        XCTAssertGreaterThan(empty.ceiling, 0)
        XCTAssertEqual(empty.ticks(), [0])
        let month = Series(summarize([], .month), metric: .total, now: now)
        let ticks = month.ticks(limit: 7)
        XCTAssertEqual(ticks.count, 7)
        XCTAssertEqual(Set(ticks).count, 7)
        XCTAssertEqual(ticks.first, 0)
        XCTAssertEqual(ticks.last, 29)
    }

    func testLatestPeakAndUndatedUsage() {
        let rows = [now.addingTimeInterval(-86400), now, nil].enumerated().map { i, date in
            Sample(key: String(i), date: date, app: "test", model: "demo", amount: Amount(output: 12))
        }
        let week = Series(summarize(rows, .week), metric: .output, now: now)
        XCTAssertEqual(week.peak, 6)
        let all = summarize(rows, .all)
        XCTAssertEqual(all.total.output, 36)
        XCTAssertEqual(Series(all, metric: .output, now: now).values, [12, 12])
    }
}
