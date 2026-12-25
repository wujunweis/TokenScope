# TokenScope

TokenScope shows local AI token usage on macOS and Windows. Select **Total tokens**, **Input**, **Output** or **Cache reads** to change the chart and its scale. The default **Compare** view plots all four metrics as percentages of their individual peaks. Choose **Line** or **Bar** to see one metric in tokens. Hover over a reading for color-coded counts and its estimated USD value.

## Windows

Use Windows 10 or 11 with the [Microsoft Edge WebView2 Runtime](https://developer.microsoft.com/microsoft-edge/webview2/). Download the **TokenScope-Windows** artifact from a successful [Windows desktop build](https://github.com/wujunweis/TokenScope/actions/workflows/windows.yml). Extract the artifact, then extract the ZIP for your processor. Choose **x64** for Intel and AMD PCs or **arm64** for Windows on ARM.

Run `TokenScope.exe` from the extracted folder. The portable executable is unsigned. The notification area icon shows today's count on hover. Close the window to keep monitoring in the tray, click the icon to reopen, or use **Quit TokenScope** to exit. CSV exports go to Downloads. WebView2 stores its local profile in `%LOCALAPPDATA%\TokenScope\WebView2`. The app keeps its usage index in memory for the current session.

### Build from source

Use Go 1.25 or later and Python 3.10 or later. Run these commands from the repository root. On Windows the tests also open the dashboard with synthetic data. The packaging script can cross-compile both architectures on macOS.

```sh
cd Windows
go mod verify
go generate icon.go
go vet ./...
go test ./...
cd ..
python3 Scripts/package-windows.py
```

Use `python` if that is your Python 3 command. The script verifies the Windows GUI executable headers and ZIP integrity and writes both ZIPs with dependency notices under `.build/Windows/`.

## macOS

Click the menu bar total to show the dashboard. Close the window to keep monitoring, or quit with ⌘Q. Launch at login is optional.

Use macOS 14 or later with Xcode and Swift 5.10 or later. For compressed Codex archives, install `zstd` in a standard Homebrew location. Quit a running copy before updating it.

```sh
swift test -c release
./Scripts/build.sh --install
open "$HOME/Applications/TokenScope.app"
```

Omit `--install` to create only `.build/TokenScope.app`. The build script signs the app locally using an ad hoc signature. For a one-time coverage report, run `.build/release/TokenScope --report`.

## Reading the dashboard

- **Overview** shows daily, weekly, 30-day or all-time totals using your local calendar. Today shows elapsed hours, the two rolling periods show days, and All time shows months.
- **Applications** and **Models** group usage by the reporting client and model label. A missing model appears as Unspecified. The export button saves application totals for the selected period to a CSV file.
- **Coverage** lists detected sources, the time of the last reading and gaps in available data. A source can have historical usage and no recent events. An empty period means no measured activity.
- **Total** equals input plus output. Cache reads are a subset of input. Input includes reported cache writes when the source counts them separately. Counts represent tokens processed, and may differ from provider billing or account quotas.

The first scan can take several minutes for large archives. Subsequent scans run roughly once a minute and reuse unchanged files. Cursor's database is checked for changes at most once every five minutes during normal operation.

## Token value

The green amounts estimate the value of measured usage at standard text API rates. Hover over a value in **Models** for the input, cache read and output rates per million tokens. Each breakdown bar shows the share of uncached input, cache reads and output. Cache reads count only once.

Both clients use a [bundled rate table](Windows/rates.json) based on [OpenAI pricing](https://developers.openai.com/api/docs/pricing?latest-pricing-expanded=true&site_locale=en) and [Anthropic pricing](https://platform.claude.com/docs/en/about-claude/pricing), checked December 25, 2026 UTC. No usage is sent to a pricing service. Estimates apply those rates to the entire selected period. Reported cache writes use the short-duration rate unless a longer duration is identified, or the base input rate if the model has no separate write price. Subscription fees, discounts, long-context surcharges, tools and other adjustments are excluded. Actual charges can differ.

A star (\*) means only part of the usage could be priced. A dash (—) means no estimate is available. Unknown models still count toward usage. CSV exports include `estimated_usd` (blank if unavailable) and `unpriced_tokens`.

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

TokenScope measures the available records for the signed-in user. A client using an embedded tool may appear under that tool. Rotated or missing logs, unsupported versions, remote activity and applications without local counters can leave gaps. Browser chats and standalone chat applications generally require an export. TokenScope does not infer usage from network volume, inspect encrypted traffic or read API credentials.

## Add a local source

Open **Coverage → Open imports folder**. On macOS this opens `~/Library/Application Support/TokenScope/Imports`. On Windows it opens `%APPDATA%\TokenScope\Imports`. Save a UTF-8 `.jsonl` file there with one record per request. Use a stable, unique `id` for each request within an application. Include the time zone on timestamps. Only import activity that other readers do not already count.

```json
{"id":"demo-001","app":"Example","timestamp":"2025-01-02T12:00:00Z","model":"demo","usage":{"input_tokens":120,"cached_input_tokens":30,"output_tokens":20}}
```

The example contributes 140 tokens. The reader also accepts `prompt_tokens` and `completion_tokens`. The usage object may be flattened. Supply only usage fields, without prompts or secrets. Records sharing the same application and ID count once.

## Privacy and storage

The app reads specific local log files and opens supported databases in read-only mode. Usage stays on the device. TokenScope does not save message bodies, run a local server or transmit usage. The macOS app caches counts, dates, app and model labels, hashed identifiers and file metadata under `~/Library/Caches/TokenScope`. This cache can outlive the original logs. Only currently discovered files contribute to the dashboard. Exports and local imports remain under your control.
