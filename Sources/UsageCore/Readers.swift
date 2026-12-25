import Foundation
import Darwin
import SQLite3

struct InputFile {
    let url: URL
    let source: Source
    var id: String { fingerprint(source.rawValue + "|" + url.path) }
}

enum ReadFailure: Error {
    case compressed, io, database
}

extension UsageDecoder {
    func read(_ url: URL) throws {
        if url.pathExtension == "sqlite" || url.pathExtension == "vscdb" || source == .openCode {
            try database(url)
        } else if url.pathExtension == "zst" {
            try decompress(url)
        } else if source == .gemini {
            consume(try Data(contentsOf: url, options: .mappedIfSafe))
        } else {
            guard let file = fopen(url.path, "r") else { throw ReadFailure.io }
            defer { fclose(file) }
            try stream(file)
        }
        finish()
    }

    private func decompress(_ url: URL) throws {
        let paths = ["/opt/homebrew/bin/zstd", "/usr/local/bin/zstd", "/usr/bin/zstd"]
        guard let exe = paths.first(where: FileManager.default.isExecutableFile(atPath:)) else { throw ReadFailure.compressed }
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: exe)
        process.arguments = ["-qdc", "--", url.path]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        process.environment = [:]
        try process.run()
        let fd = dup(pipe.fileHandleForReading.fileDescriptor)
        try? pipe.fileHandleForReading.close()
        guard fd >= 0, let file = fdopen(fd, "r") else {
            if fd >= 0 { close(fd) }
            process.terminate()
            throw ReadFailure.io
        }
        defer { fclose(file) }
        try stream(file)
        process.waitUntilExit()
        if process.terminationStatus != 0 { throw ReadFailure.io }
    }

    private func stream(_ file: UnsafeMutablePointer<FILE>) throws {
        var buffer: UnsafeMutablePointer<CChar>?
        var capacity: Int = 0
        defer { free(buffer) }
        while true {
            let count = getline(&buffer, &capacity, file)
            guard count > 0, let ptr = buffer else { break }
            lines += 1
            // Ignore unrelated records before decoding any embedded payloads.
            if source == .codex || source == .vscode {
                let bytes = UnsafeRawPointer(ptr).assumingMemoryBound(to: UInt8.self)
                let prefix = String(decoding: UnsafeBufferPointer(start: bytes, count: min(count, 220)), as: UTF8.self)
                if source == .codex {
                    guard prefix.contains("\"token_usage_record\"") || prefix.contains("\"token_count\"") ||
                            prefix.contains("\"turn_context\"") else { continue }
                } else if !prefix.contains("\"requests\"") && !prefix.contains("\"kind\":0") &&
                            !prefix.contains("\"kind\": 0") { continue }
            }
            if source == .claude && strstr(ptr, "\"usage\"") == nil { continue }
            if source == .codebuddy && strstr(ptr, ", usage: {") == nil { continue }
            if source == .antigravity && strstr(ptr, "\"input_tokens\"") == nil { continue }
            if count > 64 * 1024 * 1024 { rejected += 1; continue }
            autoreleasepool { consume(Data(bytes: ptr, count: count)) }
        }
        if ferror(file) != 0 { throw ReadFailure.io }
    }

    private func database(_ url: URL) throws {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { throw ReadFailure.database }
        sqlite3_busy_timeout(db, 500)
        let sql: String
        switch source {
        case .cursor:
            sql = """
            SELECT key, json_extract(value,'$.createdAt'), json_extract(value,'$.modelInfo.modelName'),
                   json_extract(value,'$.tokenCount.inputTokens'),json_extract(value,'$.tokenCount.outputTokens'),0
            FROM cursorDiskKV WHERE key GLOB 'bubbleId:*' AND json_valid(value)
              AND (json_extract(value,'$.tokenCount.inputTokens')>0 OR json_extract(value,'$.tokenCount.outputTokens')>0)
            """
        case .openCode:
            sql = """
            SELECT id, created_time, json_extract(data,'$.modelID'),
                json_extract(data,'$.tokens.input')+coalesce(json_extract(data,'$.tokens.cache.read'),0)+coalesce(json_extract(data,'$.tokens.cache.write'),0),
                json_extract(data,'$.tokens.output')+coalesce(json_extract(data,'$.tokens.reasoning'),0),
                json_extract(data,'$.tokens.cache.read'), json_extract(data,'$.tokens.cache.write')
            FROM (SELECT id, time_created as created_time, data FROM message)
            WHERE json_valid(data) AND json_extract(data,'$.role')='assistant'
            """
        default:
            sql = "SELECT id,strftime('%Y-%m-%dT%H:%M:%SZ',timestamp),model,tokens_prompt,tokens_generated,0 FROM tokens_generated ORDER BY id"
        }
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw ReadFailure.database }
        func string(_ i: Int32) -> String { sqlite3_column_text(stmt, i).map { String(cString: $0) } ?? "" }
        func num(_ i: Int32) -> Int64 { max(0, min(1_000_000_000_000, sqlite3_column_int64(stmt, i))) }
        while true {
            let code = sqlite3_step(stmt)
            if code == SQLITE_DONE { break }
            guard code == SQLITE_ROW else { throw ReadFailure.database }
            let stamp = string(1)
            let date = clock.date(Int64(stamp).map { NSNumber(value: $0) }) ?? clock.date(stamp)
            let written = source == .openCode ? num(6) : 0
            add(Amount(input: num(3), output: num(4), cached: num(5)), at: date, model: string(2), id: string(0),
                writes: written > 0 ? CacheWrites(total: written) : nil)
        }
    }
}

struct Discovery {
    let home: URL
    let fm = FileManager.default

    func inputs() -> [InputFile] {
        var files = [InputFile]()
        func include(_ url: URL, _ source: Source) {
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                  values.isRegularFile == true, values.isSymbolicLink != true else { return }
            files.append(InputFile(url: url, source: source))
        }
        func walk(_ relative: String, _ src: Source, _ match: (URL) -> Bool) {
            let root = home.appendingPathComponent(relative)
            guard let urls = fm.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
                                           options: [.skipsPackageDescendants]) else { return }
            for case let url as URL in urls where match(url) { include(url, src) }
        }
        func jsonl(_ url: URL) -> Bool { url.pathExtension == "jsonl" }
        for sub in ["sessions","archived_sessions"] {
            walk(".codex/" + sub, .codex) { jsonl($0) || $0.lastPathComponent.hasSuffix(".jsonl.zst") }
        }
        walk(".claude/projects", .claude, jsonl)
        walk(".gemini/antigravity/brain", .antigravity) { $0.path.hasSuffix("/.system_generated/logs/transcript.jsonl") }
        walk(".gemini/tmp", .gemini) { $0.path.contains("/chats/session-") && $0.pathExtension == "json" }
        let support = "Library/Application Support/"
        let code = support + "Code/User/"
        let workspace = home.appendingPathComponent(code + "workspaceStorage")
        for dir in (try? fm.contentsOfDirectory(at: workspace, includingPropertiesForKeys: nil)) ?? [] {
            let folder = dir.appendingPathComponent("chatSessions")
            for file in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where jsonl(file) {
                include(file, .vscode)
            }
        }
        walk(code + "globalStorage/emptyWindowChatSessions", .vscode, jsonl)
        walk(support + "CodeBuddy/logs", .codebuddy) {
            $0.lastPathComponent.hasPrefix("Tencent Cloud CodeBuddy") && $0.pathExtension == "log"
        }
        walk(support + "Trae CN/logs", .trae) {
            $0.lastPathComponent.hasPrefix("ai_") && $0.lastPathComponent.hasSuffix("_stdout.log")
        }
        let kiro = home.appendingPathComponent(support + "Kiro/User/globalStorage/kiro.kiroagent/dev_data")
        include(kiro.appendingPathComponent("devdata.sqlite"), .kiro)
        include(kiro.appendingPathComponent("tokens_generated.jsonl"), .kiro)
        let more = home.appendingPathComponent(".continue/dev_data/devdata.sqlite")
        if fm.fileExists(atPath: more.path) { include(more, .more) }
        else { walk(".continue/dev_data", .more) { $0.lastPathComponent == "tokensGenerated.jsonl" } }
        include(home.appendingPathComponent(".local/share/opencode/opencode.db"), .openCode)
        include(home.appendingPathComponent(support + "Cursor/User/globalStorage/state.vscdb"), .cursor)
        walk(support + "TokenScope/Imports", .imported, jsonl)
        return files
    }
}
