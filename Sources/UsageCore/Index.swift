import Foundation

private struct Version: Codable, Equatable {
    let size: Int
    let modified: Date
    let journal: Date?
    init(url: URL) throws {
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        size = values.fileSize ?? -1
        modified = values.contentModificationDate ?? .distantPast
        if ["sqlite","vscdb","db"].contains(url.pathExtension) {
            let wal = URL(fileURLWithPath: url.path + "-wal")
            journal = try? wal.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        } else { journal = nil }
    }
}

private struct Entry: Codable {
    let version: Version
    let samples: [Sample]
    let skipped: Int
    var includesWriteCounters: Bool? = nil
}

public final class UsageIndex {
    public static let imports = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/TokenScope/Imports")
    private let home: URL
    private let cache: URL
    private var entries: [String: Entry] = [:]
    private var previous: Snapshot?
    private let clock = ClockReader()
    private var lastCursorRead = Date.distantPast

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.home = home
        cache = home.appendingPathComponent("Library/Caches/TokenScope/v1")
        for dir in [cache,home.appendingPathComponent("Library/Application Support/TokenScope/Imports")] {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
    }

    // Call from one serial queue. A changed file is replaced, never added to its old totals.
    public func scan(progress: (Int, Int) -> Void = { _,_ in }) -> Snapshot {
        var health = Dictionary(uniqueKeysWithValues: Source.allCases.map { ($0, Health(source: $0)) })
        var active = [String: Source]()
        var dirty = previous == nil
        let files = Discovery(home: home).inputs().sorted { lhs,rhs in
            let heavy: (InputFile) -> Bool = { $0.url.pathExtension == "zst" || $0.source == .cursor }
            return !heavy(lhs) && heavy(rhs)
        }
        var lastProgress = Date.distantPast
        for (i, file) in files.enumerated() {
            if Date().timeIntervalSince(lastProgress) > 0.35 {
                progress(i, files.count)
                lastProgress = Date()
            }
            let id = file.id
            active[id] = file.source
            health[file.source]?.files += 1
            do {
                let version = try Version(url: file.url)
                if entries[id]?.version == version { continue }
                if file.source == .cursor, entries[id] != nil, Date().timeIntervalSince(lastCursorRead) < 300 { continue }
                let location = cache.appendingPathComponent(id + ".json")
                if entries[id] == nil, let data = try? Data(contentsOf: location),
                   let saved = try? JSONDecoder().decode(Entry.self, from: data), saved.version == version,
                   saved.includesWriteCounters == true || ![Source.codex, .claude, .openCode, .imported].contains(file.source) {
                    entries[id] = saved
                    dirty = true
                    continue
                }
                let decoder = UsageDecoder(source: file.source, fileID: id, clock: clock)
                try decoder.read(file.url)
                if file.source == .cursor { lastCursorRead = Date() }
                let entry = Entry(version: version, samples: Array(decoder.rows.values), skipped: decoder.rejected, includesWriteCounters: true)
                entries[id] = entry
                dirty = true
                if let blob = try? JSONEncoder().encode(entry) {
                    do { try blob.write(to: location, options: [.atomic]) }
                    catch { health[file.source]?.warning = "Cache unavailable. Counts are in memory." }
                }
            } catch {
                dirty = true
                health[file.source]?.failed += 1
                health[file.source]?.warning = error is ReadFailure && (error as? ReadFailure) == .compressed
                    ? "Install zstd to include compressed sessions." : "Some files could not be refreshed."
            }
        }
        if active.count != entries.count {
            entries = entries.filter { active[$0.key] != nil }
            dirty = true
        }
        if !dirty, let previous {
            return Snapshot(samples: previous.samples, health: previous.health, timestamp: Date())
        }
        var samples = [String: Sample]()
        var kiroDated = [String: Int]()
        var undated = [Sample]()
        func matchKey(_ s: Sample) -> String { "\(s.model)|\(s.amount.input)|\(s.amount.output)" }
        for id in active.keys.sorted() {
            guard let entry = entries[id], let source = active[id] else { continue }
            if entry.skipped > 0 {
                health[source]?.failed += 1
                health[source]?.warning = "Some records were incomplete or unsupported."
            }
            for s in entry.samples {
                if source == .kiro {
                    if s.date == nil { undated.append(s); continue }
                    kiroDated[matchKey(s), default: 0] += 1
                }
                if let prior = samples[s.key] {
                    if prior.amount.total >= s.amount.total { continue }
                } else { health[source]?.records += 1 }
                samples[s.key] = s
                if let d = s.date, d > (health[source]?.last ?? .distantPast) { health[source]?.last = d }
            }
        }
        // Kiro's JSONL can contain a superset of its timestamped SQLite rows.
        for s in undated {
            let key = matchKey(s)
            if kiroDated[key, default: 0] > 0 { kiroDated[key, default: 0] -= 1; continue }
            samples[s.key] = s
            health[.kiro]?.records += 1
            health[.kiro]?.undated += 1
        }
        let result = Snapshot(samples: Array(samples.values), health: Source.allCases.compactMap { health[$0] }, timestamp: Date())
        previous = result
        return result
    }
}
