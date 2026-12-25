# TokenScope

TokenScope is a native macOS menu bar app that reads local AI usage counters. Click the menu bar total to show the dashboard. Close the window to keep monitoring, or quit with ⌘Q. Launch at login is optional.

## Build and install

Use macOS 14 or later with Xcode and Swift 5.10 or later. For compressed Codex archives, install `zstd` in a standard Homebrew location. Quit a running copy before updating it.

```sh
swift test -c release
./Scripts/build.sh --install
open "$HOME/Applications/TokenScope.app"
```

Omit `--install` to create only `.build/TokenScope.app`. The build script signs the app locally using an ad hoc signature. For a one-time coverage report, run `.build/release/TokenScope --report`.

## Reading the dashboard

- **Overview** shows daily, weekly, 30-day or all-time totals using the Mac's local calendar. Hover over a bar or compact number for a more precise value.
- **Applications** and **Models** group usage by the reporting client and model label. A missing model appears as Unspecified. The export button saves application totals for the selected period to a CSV file.
- **Coverage** lists detected sources, the time of the last reading and gaps in available data. A source can have historical usage and no recent events. An empty period means no measured activity.
- **Total** equals input plus output. Cache reads are a subset of input. Input includes reported cache writes when the source counts them separately. Counts represent tokens processed, and may differ from provider billing or account quotas.

The first scan can take several minutes for large archives. Subsequent scans run roughly once a minute and reuse unchanged files. Cursor's database is checked for changes at most once every five minutes during normal operation.

## Sources

| Source | What is counted |
| --- | --- |
| Codex | Current and archived session JSONL, including compressed files. Per-response usage takes priority over mirrored cumulative events. Older sessions use changes in reported totals or the last request. |
| Claude Code | Local assistant message usage, deduplicated by message ID, including cache reads and writes. |
| Antigravity | Planner counters from the main transcript in each conversation, excluding duplicated detail logs. |
| VS Code Chat | Latest reported prompt and completion counters per chat request. Progress updates replace earlier counters. |
| CodeBuddy | Completed agent steps with a request ID, message ID and usage. |
| Kiro | Local token records with matching database and JSONL entries counted once where identifiable. Undated rows appear only in All time. |
| Continue | Local development metrics database, with timestamped JSONL as a fallback. |
| Gemini CLI | Saved chat message counters. |
| OpenCode | Local SQLite assistant message counters. |
| Cursor and Trae CN | Nonzero counters in local message records or agent usage blocks where available. These clients may expose no usable counters. |

TokenScope measures the available records for the signed-in macOS user. A client using an embedded tool may appear under that tool. Rotated or missing logs, unsupported versions, remote activity and applications without local counters can leave gaps. Browser chats and standalone chat applications generally require an export. TokenScope does not infer usage from network volume, inspect encrypted traffic or read API credentials.

## Add a local source

Open **Coverage → Open imports folder**. Save a UTF-8 `.jsonl` file there with one record per request. Use a stable, unique `id` for each request within an application. Include the time zone on timestamps. Only import activity that other readers do not already count.

```json
{"id":"demo-001","app":"Example","timestamp":"2025-01-02T12:00:00Z","model":"demo","usage":{"input_tokens":120,"cached_input_tokens":30,"output_tokens":20}}
```

The example contributes 140 tokens. The reader also accepts `prompt_tokens` and `completion_tokens`. The usage object may be flattened. Supply only usage fields, without prompts or secrets. Records sharing the same application and ID count once.

## Privacy and storage

The app reads specific local log files and opens supported databases in read-only mode. It keeps counts, dates, app and model labels, hashed identifiers and file metadata under `~/Library/Caches/TokenScope`. It does not save message bodies, run a local server, or transmit usage. The cache can outlive the original logs, but only currently discovered files contribute to the dashboard. Exports and the contents of `~/Library/Application Support/TokenScope/Imports` remain under your control.
