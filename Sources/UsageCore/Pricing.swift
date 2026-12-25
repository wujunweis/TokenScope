import Foundation

// All rates are standard text USD per million tokens. Both clients use rates.json.
public struct TokenRate: Decodable, Sendable {
    let models: [String]
    public let input, read, output: Double
    let write, longWrite: Double?

    private static let rates: [String: TokenRate] = {
        let bundle = Bundle.main
        let url: URL
        if let installed = bundle.url(forResource: "TokenRates", withExtension: "json") {
            url = installed
        } else {
            guard bundle.bundleURL.pathExtension != "app" else { return [:] }
            // Unbundled SwiftPM executables and tests read the same source file.
            url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Windows/rates.json")
        }
        guard let data = try? Data(contentsOf: url),
              let rows = try? JSONDecoder().decode([TokenRate].self, from: data) else { return [:] }
        var table = [String: TokenRate]()
        for row in rows {
            for model in row.models { table[model] = row }
        }
        return table
    }()

    public static func lookup(_ model: String) -> TokenRate? {
        let id = model.lowercased()
        if id.hasPrefix("openai/gpt-") || id.hasPrefix("anthropic/claude-") {
            return rates[String(id.drop(while: { $0 != "/" }).dropFirst())]
        }
        return rates[id]
    }
}

struct CacheWrites: Codable, Sendable {
    var total: Int64
    var long: Int64 = 0
}

public struct TokenValue: Sendable {
    public private(set) var usd = 0.0
    public private(set) var priced: Int64 = 0
    public private(set) var unpriced: Int64 = 0
    public init() {}

    init(_ sample: Sample) {
        let counts = sample.amount
        guard let rate = TokenRate.lookup(sample.model) else {
            unpriced = counts.total
            return
        }
        priced = counts.total
        let fresh = counts.input - counts.cached
        let writes = min(fresh, max(0, sample.writes?.total ?? 0))
        let long = min(writes, max(0, sample.writes?.long ?? 0))
        let base = Double(fresh - writes) * rate.input + Double(counts.cached) * rate.read
        let storage = Double(writes - long) * (rate.write ?? rate.input) + Double(long) * (rate.longWrite ?? rate.input)
        usd = (base + storage + Double(counts.output) * rate.output) / 1_000_000
    }

    static func += (lhs: inout TokenValue, rhs: TokenValue) {
        lhs.usd += rhs.usd
        lhs.priced += rhs.priced
        lhs.unpriced += rhs.unpriced
    }
}
