import Foundation

public enum Metric: String, CaseIterable {
    case total = "Total tokens", input = "Input", output = "Output", cached = "Cache reads"

    public func value(_ amount: Amount) -> Int64 {
        switch self {
        case .total: return amount.total
        case .input: return amount.input
        case .output: return amount.output
        case .cached: return amount.cached
        }
    }
}

public struct Series {
    public let values: [Int64]
    public let peak: Int?
    public let ceiling: Double
    public let slots: Int

    public init(_ summary: Summary, metric: Metric, now: Date = Date()) {
        slots = summary.bins.count
        let visible = summary.bins.prefix(while: { $0.date <= now }).map { metric.value($0.amount) }
        values = visible
        let high = visible.max() ?? 0
        peak = high > 0 ? visible.lastIndex(of: high) : nil
        let unit = pow(10.0, floor(log10(max(1, Double(high) / 4))))
        ceiling = 4 * unit * max(1, ceil(Double(high) / (4 * unit)))
    }

    public func ticks(limit: Int = 7) -> [Int] {
        let count = min(max(1, limit), slots)
        guard count > 1 else { return slots == 0 ? [] : [0] }
        return (0..<count).map { Int((Double($0 * (slots - 1)) / Double(count - 1)).rounded()) }
    }
}
