import SwiftUI
import UsageCore

enum Ink {
    static let text = Color(red: 0.10, green: 0.16, blue: 0.21)
    static let muted = Color(red: 0.34, green: 0.40, blue: 0.46)
    static let accent = Color(red: 0.01, green: 0.46, blue: 0.40)
    static let mint = Color(red: 0.43, green: 0.94, blue: 0.78)
    static let sidebar = Color(red: 0.065, green: 0.13, blue: 0.16)
    static let page = Color(red: 0.955, green: 0.966, blue: 0.97)
    static let orange = Color(red: 0.99, green: 0.60, blue: 0.29)
    static let lavender = Color(red: 0.46, green: 0.44, blue: 0.80)
    static let line = Color.black.opacity(0.065)
}

private extension View {
    func panel() -> some View {
        padding(18).background(Color.white, in: RoundedRectangle(cornerRadius: 15))
            .overlay(RoundedRectangle(cornerRadius: 15).stroke(Ink.line))
    }
    func sectionTitle() -> some View { font(.system(size: 15, weight: .semibold)).foregroundStyle(Ink.text) }
}

private enum Page: String, CaseIterable {
    case overview = "Overview", apps = "Applications", models = "Models", coverage = "Coverage"
    var symbol: String {
        switch self {
        case .overview: return "square.grid.2x2.fill"
        case .apps: return "macwindow.on.rectangle"
        case .models: return "cube"
        case .coverage: return "antenna.radiowaves.left.and.right"
        }
    }
}

struct Dashboard: View {
    @ObservedObject var monitor: Monitor
    @State private var page = Page.overview
    @State private var metric = Metric.total
    private var summary: Summary { monitor.summary }
    private var measured: Int { monitor.snapshot.health.filter { $0.records > 0 }.count }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            VStack(spacing: 0) {
                top
                if !monitor.ready {
                    Spacer()
                    VStack(spacing: 15) {
                        Image(systemName: "chart.bar.xaxis").font(.system(size: 40)).foregroundStyle(Ink.accent)
                        Text("Indexing local usage").font(.title2.weight(.semibold))
                        ProgressView(value: monitor.progress).frame(width: 290).tint(Ink.accent)
                        Text("\(Int(monitor.progress * 100))%  ·  The first scan includes historical sessions.")
                            .foregroundStyle(Ink.muted)
                    }
                    Spacer()
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 15) {
                            if page == .coverage { coverage }
                            else {
                                metrics
                                if page == .overview { Activity(summary: summary, period: monitor.period, metric: metric) }
                                ranking
                            }
                        }.padding(.horizontal, 26).padding(.bottom, 20)
                    }
                }
                footer
            }.background(Ink.page)
        }
        .frame(minWidth: 890, minHeight: 615)
        .foregroundStyle(Ink.text).tint(Ink.accent)
        .preferredColorScheme(.light)
        .ignoresSafeArea(.container, edges: .top)
        .alert("TokenScope", isPresented: Binding(get: { monitor.alert != nil }, set: { _ in monitor.alert = nil })) {
            Button("OK", role: .cancel) {}
        } message: { Text(monitor.alert ?? "") }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 10) {
                Image(systemName: "waveform.path.ecg").font(.system(size: 19, weight: .bold))
                    .frame(width: 33, height: 33).background(Ink.mint, in: RoundedRectangle(cornerRadius: 10)).foregroundStyle(Ink.sidebar)
                Text("TokenScope").font(.system(size: 17, weight: .bold, design: .rounded))
            }.padding(.leading, 8).padding(.bottom, 29)
            Text("WORKSPACE").font(.system(size: 10, weight: .bold)).tracking(1.4)
                .foregroundStyle(.white.opacity(0.53)).padding(.leading, 12).padding(.bottom, 5)
            ForEach(Page.allCases, id: \.self) { p in
                Button {
                    page = p
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: p.symbol).frame(width: 20)
                        Text(p.rawValue).font(.system(size: 13, weight: page == p ? .semibold : .regular))
                        Spacer()
                    }
                    .padding(.horizontal, 12).frame(height: 39)
                    .foregroundStyle(page == p ? Ink.mint : Color.white.opacity(0.80))
                    .background(page == p ? Ink.mint.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 9))
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            Spacer()
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 7) {
                    Image(systemName: "lock.fill").foregroundStyle(Ink.mint)
                    Text("Local only").fontWeight(.semibold)
                }
                Text("Usage stays on this Mac.").font(.caption).foregroundStyle(.white.opacity(0.68))
                Divider().overlay(.white.opacity(0.1))
                Toggle("Launch at login", isOn: Binding(get: { monitor.login }, set: { monitor.toggleLogin($0) }))
                    .toggleStyle(.switch).controlSize(.small).tint(Ink.accent)
                Button { NSApp.terminate(nil) } label: { Label("Quit TokenScope", systemImage: "power") }
                    .buttonStyle(.plain).font(.caption).foregroundStyle(.white.opacity(0.7))
            }.padding(.horizontal, 10).padding(.bottom, 22)
        }
        .padding(.horizontal, 13).padding(.top, 49)
        .frame(width: 198).frame(maxHeight: .infinity)
        .background(Ink.sidebar).foregroundStyle(.white)
    }

    private var top: some View {
        HStack(spacing: 12) {
            Text(page.rawValue).font(.system(size: 26, weight: .bold, design: .rounded))
            Spacer()
            if page != .coverage {
                Picker("Period", selection: $monitor.period) {
                    ForEach(Period.allCases) { p in Text(p.rawValue).tag(p) }
                }.pickerStyle(.segmented).frame(width: 295).labelsHidden()
                Button { monitor.exportReport() } label: { Image(systemName: "square.and.arrow.down") }
                    .help("Export application totals to CSV").disabled(summary.count == 0)
            }
            Button { monitor.refresh() } label: { Image(systemName: "arrow.clockwise") }
                .help("Refresh usage").disabled(monitor.busy)
        }.padding(.horizontal, 26).padding(.top, 40).padding(.bottom, 18)
    }

    private var metrics: some View {
        HStack(spacing: 12) {
            ForEach(Metric.allCases, id: \.self) { item in
                let selected = page == .overview && metric == item
                let value = item.value(summary.total)
                Button {
                    metric = item
                    page = .overview
                } label: {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack(spacing: 5) {
                            Image(systemName: item.icon)
                            Text(item.rawValue)
                            Spacer()
                            if selected { Image(systemName: "checkmark.circle.fill") }
                        }.font(.system(size: 12, weight: .semibold)).foregroundStyle(item.tone)
                        HStack(alignment: .center, spacing: 6) {
                            Text(summary.count > 0 ? value.short : "—")
                                .font(.system(size: 26, weight: .bold, design: .rounded)).monospacedDigit()
                                .lineLimit(1).minimumScaleFactor(0.68)
                            Spacer(minLength: 0)
                            Sparkline(series: Series(summary, metric: item), color: item.tone)
                        }
                        Text(metricNote(item)).font(.caption).foregroundStyle(Ink.muted)
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(15)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).fill(item.tone.opacity(selected ? 0.055 : 0)))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(selected ? item.tone : Ink.line, lineWidth: selected ? 1.6 : 1))
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).help("Plot " + item.rawValue.lowercased() + " · " + value.formatted())
                .accessibilityLabel(item.rawValue).accessibilityValue(value.formatted())
            }
        }
    }

    private func metricNote(_ item: Metric) -> String {
        switch item {
        case .total: return "\(summary.apps.count) measured apps"
        case .input: return "Includes cache reads"
        case .output: return "Generated tokens"
        case .cached: return "Reported subset"
        }
    }

    private var ranking: some View {
        let models = page == .models
        let sorted = (models ? summary.models : summary.apps).sorted {
            $0.value.total == $1.value.total ? $0.key < $1.key : $0.value.total > $1.value.total
        }
        let rows = Array(sorted.prefix(page == .overview ? 4 : sorted.count))
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(models ? "Usage by model" : "Usage by application").sectionTitle()
                Spacer()
                if page == .overview {
                    Button("View all  ›") { page = .apps }.buttonStyle(.plain).foregroundStyle(Ink.accent)
                }
            }
            if rows.isEmpty {
                Button("No measured activity. View coverage") { page = .coverage }
                    .buttonStyle(.plain).foregroundStyle(Ink.muted).padding(.vertical)
            } else {
                HStack {
                    Text(models ? "Model" : "Application").frame(width: 185, alignment: .leading)
                    Text("Share")
                    Spacer()
                    ForEach(["Input","Output","Total"], id: \.self) { name in
                        Text(name).frame(width: 80, alignment: .trailing)
                    }
                }.font(.caption).foregroundStyle(Ink.muted)
                ForEach(rows.indices, id: \.self) { i in
                    let row = rows[i]
                    let fraction = Double(row.value.total) / Double(max(1, summary.total.total))
                    let tone = [Ink.accent,Ink.lavender,Color.blue,Ink.orange,Color.pink][i%5]
                    HStack(spacing: 8) {
                        HStack(spacing: 8) {
                            Text(String(row.key.prefix(1)).uppercased()).font(.caption.weight(.bold)).foregroundStyle(tone)
                                .frame(width: 23, height: 23).background(tone.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                            Text(row.key).lineLimit(1).help(row.key)
                        }.frame(width: 185, alignment: .leading)
                        GeometryReader { g in
                            Capsule().fill(Ink.page).overlay(alignment: .leading) {
                                Capsule().fill(tone).frame(width: max(2, fraction * g.size.width))
                            }
                        }.frame(height: 7)
                        Text(fraction.formatted(.percent.precision(.fractionLength(1)))).font(.caption)
                            .foregroundStyle(Ink.muted).frame(width: 49, alignment: .trailing)
                        number(row.value.input)
                        number(row.value.output)
                        number(row.value.total).fontWeight(.semibold)
                    }.font(.system(size: 12)).monospacedDigit()
                }
            }
        }.panel()
    }

    private func number(_ value: Int64) -> some View {
        Text(value.short).help(value.formatted()).frame(width: 80, alignment: .trailing)
    }

    private var coverage: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("What this Mac can measure").sectionTitle()
                Text("Totals come from locally reported token usage. Apps without readable counters, including browser chats and standalone ChatGPT, are outside these totals. Missing data does not mean zero usage.")
                    .foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
                Button("Open imports folder") { NSWorkspace.shared.open(UsageIndex.imports) }
            }.frame(maxWidth: .infinity, alignment: .leading).panel()
            VStack(spacing: 13) {
                ForEach(monitor.snapshot.health, id: \.source) { h in
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(h.source.rawValue).fontWeight(.semibold)
                            Text(h.warning ?? h.source.detail).font(.caption).foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 4) {
                            Text(h.status).fontWeight(.semibold).foregroundStyle(h.failed > 0 ? Color.orange : h.records > 0 ? Ink.accent : Ink.muted)
                            Text(h.last?.formatted(date: .abbreviated, time: .shortened) ?? (h.files == 1 ? "1 file" : "\(h.files) files"))
                                .foregroundStyle(Ink.muted).font(.caption)
                        }
                    }
                    if h.source != .imported { Divider() }
                }
            }.panel()
        }
    }

    private var footer: some View {
        HStack(spacing: 7) {
            Circle().fill(monitor.busy ? Ink.orange : Ink.accent).frame(width: 7, height: 7)
            Text(monitor.busy ? "Reading local counters…" : "Updated \(monitor.snapshot.timestamp.formatted(date: .omitted, time: .standard))")
            Spacer()
            Button("\(measured) sources measured  ·  View coverage") { page = .coverage }
                .buttonStyle(.plain).foregroundStyle(Ink.accent)
        }.font(.caption).foregroundStyle(Ink.muted).padding(.horizontal, 26).padding(.vertical, 12)
    }
}
