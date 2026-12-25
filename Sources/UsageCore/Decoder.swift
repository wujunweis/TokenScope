import Foundation

typealias Object = [String: Any]
extension Dictionary where Key == String, Value == Any {
    func text(_ key: String) -> String { self[key] as? String ?? "" }
    func obj(_ key: String) -> Object { self[key] as? Object ?? [:] }
    func n(_ key: String) -> Int64 {
        guard let x = self[key] as? NSNumber, CFGetTypeID(x) != CFBooleanGetTypeID() else { return 0 }
        return (0...1_000_000_000_000).contains(x.int64Value) ? x.int64Value : 0
    }
}

final class ClockReader {
    private let regular = ISO8601DateFormatter()
    private let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private let local: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()

    func date(_ field: Any?) -> Date? {
        if let n = field as? NSNumber {
            let v = n.doubleValue
            guard v.isFinite && v > 0 && v < 1e14 else { return nil }
            return Date(timeIntervalSince1970: v > 1e11 ? v / 1000 : v)
        }
        guard let s = field as? String, !s.isEmpty else { return nil }
        return s.contains(".") ? fractional.date(from: s) : regular.date(from: s)
    }
    func localDate(_ s: String) -> Date? { local.date(from: s) }
}

func safeLabel(_ raw: String, fallback: String) -> String {
    let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !s.isEmpty, s.count <= 100, !s.contains("://"), !s.contains("@"),
          !s.hasPrefix("/"), !s.hasPrefix("sk-"), s.rangeOfCharacter(from: .controlCharacters) == nil
    else { return fallback }
    return s
}

final class UsageDecoder {
    let source: Source
    let fileID: String
    let clock: ClockReader
    var lines = 0
    var rejected = 0
    var rows = [String: Sample]()
    private var modern = false
    private var legacy = Amount()
    private var legacyModel = ""
    private var requests: [Int: Object] = [:]
    private var pendingTrae: Object = [:]
    private var logDate: Date?

    init(source: Source, fileID: String, clock: ClockReader = ClockReader()) {
        self.source = source
        self.fileID = fileID
        self.clock = clock
    }

    func add(_ amount: Amount, at date: Date?, model: String = "", id: String = "", app: String? = nil, writes: CacheWrites? = nil) {
        guard amount.total > 0 else { return }
        guard let date = date else {
            if source == .kiro { insert(amount, nil, model, id, app, writes) }
            else { rejected += 1 }
            return
        }
        guard date.timeIntervalSince1970 > 0 && date.timeIntervalSinceNow < 86400 else { rejected += 1; return }
        insert(amount, date, model, id, app, writes)
    }

    private func insert(_ value: Amount, _ date: Date?, _ model: String, _ id: String, _ app: String?, _ writes: CacheWrites?) {
        let label = app ?? source.rawValue
        let unique = id.isEmpty ? "\(fileID):\(lines)" : id
        let key = fingerprint("\(source.rawValue)|\(label)|\(unique)")
        rows[key] = Sample(key: key, date: date, app: label, model: safeLabel(model, fallback: "Unspecified"), amount: value, writes: writes)
    }

    func consume(_ data: Data) {
        if source == .codebuddy || source == .trae {
            log(String(decoding: data, as: UTF8.self))
            return
        }
        guard let o = try? JSONSerialization.jsonObject(with: data) as? Object else {
            rejected += 1
            return
        }
        switch source {
        case .codex:
            let payload = o.obj("payload")
            switch o.text("type") {
            case "turn_context": legacyModel = payload.text("model")
            case "token_usage_record":
                let usage = payload.obj("usage")
                guard !usage.isEmpty else { return }
                modern = true
                let id = payload.text("response_id")
                add(openAI(usage), at: clock.date(o["timestamp"]), model: payload.text("model"), id: id,
                    writes: cacheWrites(usage))
            case "event_msg" where !modern && payload.text("type") == "token_count":
                let info = payload.obj("info")
                let total = openAI(info.obj("total_token_usage"))
                guard total.total > 0, total != legacy else { return }
                let last = openAI(info.obj("last_token_usage"))
                let delta = total.total > legacy.total ? total.delta(since: legacy) : last
                legacy = total
                // A resumed session can start with inherited cumulative counters.
                add(last.total > 0 ? last : delta, at: clock.date(o["timestamp"]), model: legacyModel)
            default: break
            }
        case .claude:
            let m = o.obj("message")
            guard o.text("type") == "assistant", m.text("model") != "<synthetic>" else { return }
            let u = m.obj("usage")
            let read = u.n("cache_read_input_tokens")
            let creation = u.obj("cache_creation")
            let long = creation.n("ephemeral_1h_input_tokens")
            let written = max(u.n("cache_creation_input_tokens"), long + creation.n("ephemeral_5m_input_tokens"))
            let amount = Amount(input: u.n("input_tokens") + read + written,
                                output: u.n("output_tokens"), cached: read)
            add(amount, at: clock.date(o["timestamp"]), model: m.text("model"),
                id: m.text("id").isEmpty ? o.text("requestId") : m.text("id"),
                writes: written > 0 ? CacheWrites(total: written, long: long) : nil)
        case .antigravity:
            let cached = o.n("cache_read_tokens")
            add(Amount(input: o.n("input_tokens") + cached, output: o.n("output_tokens"), cached: cached),
                at: clock.date(o["created_at"]), model: o.text("model"),
                id: fileID + ":\(o.n("step_index")):" + o.text("created_at"))
        case .vscode:
            vscode(o)
        case .kiro, .more:
            add(Amount(input: o.n("promptTokens"), output: o.n("generatedTokens")),
                at: clock.date(o["timestamp"]), model: o.text("model"))
        case .gemini:
            for m in o["messages"] as? [Object] ?? [] where m.text("type") == "gemini" {
                let u = m.obj("tokens")
                let output = u.n("output") + u.n("thoughts")
                let input = u.n("total") > 0 ? max(0, u.n("total") - output) : u.n("input") + u.n("tool")
                add(Amount(input: input, output: output, cached: u.n("cached")), at: clock.date(m["timestamp"]),
                    model: m.text("model"), id: m.text("id").isEmpty ? fileID + m.text("timestamp") : m.text("id"))
            }
        case .imported:
            let app = safeLabel(o.text("app"), fallback: "")
            let usage = o.obj("usage").isEmpty ? o : o.obj("usage")
            let amount = openAI(usage)
            guard !app.isEmpty, !o.text("id").isEmpty, amount.total > 0 else { rejected += 1; return }
            add(amount, at: clock.date(o["timestamp"]), model: o.text("model"), id: o.text("id"), app: app + " · Import",
                writes: cacheWrites(usage))
        default: break
        }
    }

    private func cacheWrites(_ usage: Object) -> CacheWrites? {
        let written = usage.n("cache_write_input_tokens")
        return written > 0 ? CacheWrites(total: written) : nil
    }

    private func openAI(_ u: Object) -> Amount {
        let input = u["input_tokens"] != nil ? u.n("input_tokens") : u.n("prompt_tokens")
        let output = u["output_tokens"] != nil ? u.n("output_tokens") : u.n("completion_tokens")
        let cached = max(u.n("cached_input_tokens"), u.obj("input_tokens_details").n("cached_tokens"),
                         u.obj("prompt_tokens_details").n("cached_tokens"))
        return Amount(input: input, output: output, cached: cached)
    }

    // VS Code stores a snapshot followed by indexed patches. Only the last
    // totals per request count, even if progress was emitted many times.
    private func vscode(_ o: Object) {
        let path = o["k"] as? [Any] ?? []
        let fields: Set<String> = ["requestId", "timestamp", "modelId", "promptTokens", "completionTokens", "result"]
        func thin(_ item: Object) -> Object {
            var r = item.filter { fields.contains($0.key) }
            let m = item.obj("result").obj("metadata")
            r["result"] = m.filter { ["promptTokens", "outputTokens", "resolvedModel"].contains($0.key) }
            return r
        }
        if path.isEmpty {
            requests.removeAll()
            for (i, item) in ((o.obj("v")["requests"] as? [Object]) ?? []).enumerated() { requests[i] = thin(item) }
            return
        }
        guard path.first as? String == "requests" else { return }
        if path.count == 1 {
            let offset = o["i"] as? Int ?? (o.n("kind") == 2 ? requests.count : 0)
            requests = requests.filter { $0.key < offset }
            for (i, item) in (o["v"] as? [Object] ?? []).enumerated() { requests[offset + i] = thin(item) }
        } else if let i = path[1] as? Int {
            if path.count == 2 { requests[i] = thin(o.obj("v")) }
            else if path.count == 3, let name = path[2] as? String, fields.contains(name) {
                requests[i, default: [:]][name] = name == "result" ? thin(["result": o.obj("v")])["result"] : o["v"]
            }
        }
    }

    func finish() {
        for (i, r) in requests {
            let metadata = r.obj("result")
            let input = r.n("promptTokens") > 0 ? r.n("promptTokens") : metadata.n("promptTokens")
            let output = r.n("completionTokens") > 0 ? r.n("completionTokens") : metadata.n("outputTokens")
            add(Amount(input: input, output: output), at: clock.date(r["timestamp"]),
                model: metadata.text("resolvedModel").isEmpty ? r.text("modelId") : metadata.text("resolvedModel"),
                id: r.text("requestId").isEmpty ? "\(fileID):\(i)" : r.text("requestId"))
        }
    }

    private func log(_ line: String) {
        if source == .codebuddy {
            guard let start = line.range(of: "requestId: "), let end = line.range(of: ", usage: {"),
                  start.upperBound < end.lowerBound, let closing = line[end.upperBound...].firstIndex(of: "}") else { return }
            let raw = "{" + line[end.upperBound...closing]
            guard let u = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? Object else { rejected += 1; return }
            let step = line.range(of: "step: ")?.lowerBound ?? start.lowerBound
            guard step < end.lowerBound else { return }
            let id = String(line[step..<end.lowerBound])
            add(Amount(input: u.n("inputTokens"), output: u.n("outputTokens"), cached: u.n("cacheTokens")),
                at: clock.localDate(String(line.prefix(23))), id: id)
        } else {
            if let date = clock.localDate(String(line.prefix(23))) { logDate = date }
            for key in ["prompt_tokens", "completion_tokens", "total_tokens"] {
                guard let pos = line.range(of: "\"\(key)\":"),
                      let count = Int64(line[pos.upperBound...].drop(while: { $0.isWhitespace }).prefix(while: { $0.isNumber })) else { continue }
                pendingTrae[key] = count
            }
            if pendingTrae.count == 3 {
                let amount = openAI(pendingTrae)
                if amount.total == pendingTrae.n("total_tokens") { add(amount, at: logDate) }
                pendingTrae.removeAll()
            }
        }
    }
}
