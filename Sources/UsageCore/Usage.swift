import Foundation
import CryptoKit

public enum Source: String, CaseIterable, Codable, Sendable {
    case codex = "Codex", claude = "Claude Code", antigravity = "Antigravity"
    case vscode = "VS Code Chat", codebuddy = "CodeBuddy", kiro = "Kiro"
    case more = "Continue", gemini = "Gemini CLI", openCode = "OpenCode"
    case cursor = "Cursor", trae = "Trae CN", imported = "Local imports"

    public var detail: String {
        switch self {
        case .codex: return "Live and archived sessions. Compressed logs require zstd."
        case .claude: return "Claude Code sessions, including local subagents."
        case .antigravity: return "Planner usage from conversation transcripts."
        case .vscode: return "Latest reported totals per chat request, including Copilot."
        case .codebuddy: return "Completed steps with request IDs and usage counters."
        case .kiro: return "Rows without a timestamp appear only in All time."
        case .more: return "Local development data for generated tokens."
        case .gemini: return "Saved Gemini CLI chat usage."
        case .openCode: return "Assistant usage in the local message database."
        case .cursor: return "Only nonzero local message counters can be measured."
        case .trae: return "Only nonzero usage blocks in local agent logs."
        case .imported: return "Drop supported JSONL usage exports in the Imports folder."
        }
    }
}

public struct Amount: Codable, Equatable, Sendable {
    public var input: Int64 = 0
    public var output: Int64 = 0
    public var cached: Int64 = 0    // Included in input
    public var total: Int64 { input + output }

    public init(input: Int64 = 0, output: Int64 = 0, cached: Int64 = 0) {
        self.input = max(0, input)
        self.output = max(0, output)
        self.cached = max(0, min(self.input, cached))
    }

    public static func + (lhs: Self, rhs: Self) -> Self {
        Self(input: lhs.input + rhs.input, output: lhs.output + rhs.output, cached: lhs.cached + rhs.cached)
    }

    func delta(since old: Self) -> Self {
        Self(input: input - old.input, output: output - old.output, cached: cached - old.cached)
    }
}

func fingerprint(_ raw: String) -> String {
    Data(SHA256.hash(data: Data(raw.utf8)).prefix(16)).base64EncodedString()
        .replacingOccurrences(of: "/", with: "_")
}

public struct Sample: Codable, Sendable {
    let key: String
    public let date: Date?
    public let app: String
    public let model: String
    public let amount: Amount
    var writes: CacheWrites? = nil
}

public struct Health: Sendable {
    public let source: Source
    public var files = 0
    public var failed = 0
    public var records = 0
    public var undated = 0
    public var last: Date?
    public var warning: String?
    public var status: String {
        if failed > 0 { return records > 0 ? "Partial" : "Read error" }
        if records > 0 { return undated == records ? "Undated" : "Measured" }
        return files == 0 ? "No logs" : "No counts"
    }
}

public struct Snapshot: Sendable {
    public let samples: [Sample]
    public let health: [Health]
    public let timestamp: Date
    public static let empty = Snapshot(samples: [], health: [], timestamp: .distantPast)
}

public enum Period: String, CaseIterable, Identifiable {
    case today = "Today", week = "7 days", month = "30 days", all = "All time"
    public var id: Self { self }

    public func start(at now: Date = Date(), calendar: Calendar = .current) -> Date? {
        if self == .all { return nil }
        let offset = self == .today ? 0 : (self == .week ? -6 : -29)
        return calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now))
    }
}

public struct Summary {
    public var total = Amount()
    public var apps = [String: Amount]()
    public var models = [String: Amount]()
    public var bins = [(date: Date, amount: Amount)]()
    public private(set) var value = TokenValue()
    public private(set) var appValues = [String: TokenValue]()
    public private(set) var modelValues = [String: TokenValue]()
    public private(set) var binValues = [TokenValue]()
    public var undated: Int64 = 0
    public var count = 0

    public init(_ snapshot: Snapshot, period: Period, now: Date = Date(), calendar: Calendar = .current) {
        let start = period.start(at: now, calendar: calendar)
        let unit: Calendar.Component = period == .today ? .hour : (period == .all ? .month : .day)
        var chart: [Date: Amount] = [:]
        var prices = [Date: TokenValue]()
        for s in snapshot.samples {
            var interval: Date?
            if let date = s.date {
                guard date <= now, date >= (start ?? .distantPast) else { continue }
                if let bucket = calendar.dateInterval(of: unit, for: date)?.start {
                    interval = bucket
                    chart[bucket, default: Amount()] = (chart[bucket] ?? Amount()) + s.amount
                }
            } else {
                guard period == .all else { continue }
                undated += s.amount.total
            }
            let estimate = TokenValue(s)
            if let interval { prices[interval, default: TokenValue()] += estimate }
            value += estimate
            appValues[s.app, default: TokenValue()] += estimate
            modelValues[s.model, default: TokenValue()] += estimate
            apps[s.app] = (apps[s.app] ?? Amount()) + s.amount
            models[s.model] = (models[s.model] ?? Amount()) + s.amount
            total = total + s.amount
            count += 1
        }
        let end = period == .today ? (calendar.dateInterval(of: .day, for: now)?.end ?? now) : now.addingTimeInterval(1)
        var cursor = start ?? chart.keys.min() ?? calendar.dateInterval(of: .month, for: now)!.start
        while cursor < end && bins.count < 1500 {
            bins.append((cursor, chart[cursor] ?? Amount()))
            binValues.append(prices[cursor] ?? TokenValue())
            guard let next = calendar.date(byAdding: unit, value: 1, to: cursor) else { break }
            cursor = next
        }
    }

    public var csv: String {
        var lines = ["application,input_including_cache,output,cached_subset,total,estimated_usd,unpriced_tokens"]
        for name in apps.keys.sorted() {
            guard let amount = apps[name] else { continue }
            let safe = "=+-@".contains(name.first ?? " ") ? "'" + name : name
            let cell = "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
            let estimate = appValues[name] ?? TokenValue()
            let usd = estimate.priced == 0 ? "" : String(format: "%.8f", locale: Locale(identifier: "en_US_POSIX"), estimate.usd)
            lines.append("\(cell),\(amount.input),\(amount.output),\(amount.cached),\(amount.total),\(usd),\(estimate.unpriced)")
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
