import SwiftUI
import Charts
import UsageCore

private enum Ink {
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
    @State private var selected: Date?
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
                                if page == .overview { timeline }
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

    private func metric(_ title: String, _ value: Int64, _ icon: String, _ color: Color, note: String) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(title, systemImage: icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(color)
            Text(summary.count > 0 ? value.short : "—").font(.system(size: 28, weight: .bold, design: .rounded))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).help(value.formatted())
            Text(note).font(.caption).lineLimit(1).foregroundStyle(Ink.muted).minimumScaleFactor(0.8)
        }.frame(maxWidth: .infinity, alignment: .leading).panel()
    }

    private var metrics: some View {
        HStack(spacing: 12) {
            metric("Total tokens", summary.total.total, "sum", Ink.text, note: "\(summary.apps.count) measured apps")
            metric("Input", summary.total.input, "arrow.down.left", Ink.accent, note: "Includes cache reads")
            metric("Output", summary.total.output, "arrow.up.right", Color(red: 0.68,green: 0.30,blue: 0.04), note: "Generated tokens")
            metric("Cache reads", summary.total.cached, "bolt", Ink.lavender, note: "Reported subset")
        }
    }

    private func tick(_ date: Date) -> String {
        switch monitor.period {
        case .today: return date.formatted(.dateTime.hour())
        case .all: return date.formatted(.dateTime.month(.abbreviated).year(.twoDigits))
        default: return date.formatted(.dateTime.month(.abbreviated).day())
        }
    }

    private var timeline: some View {
        let bars = summary.bins
        let step = max(1, Int(ceil(Double(bars.count) / 8.0)))
        let keys = Array(stride(from: 0, to: bars.count, by: step))
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Token activity").sectionTitle()
                Spacer()
                legend("Input", Ink.accent)
                legend("Output", Ink.orange)
            }
            if bars.contains(where: { $0.amount.total > 0 }) {
                Chart {
                    ForEach(bars.indices, id: \.self) { i in
                        let x = Double(i)
                        let input = Double(bars[i].amount.input)
                        let total = Double(bars[i].amount.total)
                        RectangleMark(xStart: .value("Start", x - 0.29), xEnd: .value("End", x + 0.29),
                                      yStart: .value("Base", 0.0), yEnd: .value("Input", input))
                            .foregroundStyle(Ink.accent)
                            .accessibilityLabel(tick(bars[i].date) + " input")
                            .accessibilityValue(bars[i].amount.input.formatted())
                        RectangleMark(xStart: .value("Start", x - 0.29), xEnd: .value("End", x + 0.29),
                                      yStart: .value("Base", input), yEnd: .value("Total", total))
                            .foregroundStyle(Ink.orange)
                            .accessibilityLabel(tick(bars[i].date) + " output")
                            .accessibilityValue(bars[i].amount.output.formatted())
                    }
                }
                .chartXScale(domain: -0.5...max(0.5, Double(bars.count) - 0.5))
                .chartXAxis {
                    AxisMarks(values: keys.map { Double($0) }) { v in
                        if let position = v.as(Double.self), bars.indices.contains(Int(position)) {
                            let i = Int(position)
                            AxisValueLabel { Text(tick(bars[i].date)).font(.system(size: 10)) }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [4, 3]))
                        if let n = v.as(Double.self) { AxisValueLabel { Text(Int64(n).short).font(.caption2) } }
                    }
                }
                .chartOverlay { proxy in
                    GeometryReader { geo in
                        Rectangle().fill(.clear).contentShape(Rectangle()).onContinuousHover { phase in
                            switch phase {
                            case .active(let point):
                                if let frame = proxy.plotFrame {
                                    let plot = geo[frame]
                                    let index = Int(floor((point.x - plot.minX) * CGFloat(bars.count) / max(1, plot.width)))
                                    selected = bars.indices.contains(index) ? bars[index].date : nil
                                }
                            case .ended: selected = nil
                            }
                        }
                    }
                }
                .frame(height: 145)
            } else {
                Text("No timestamped usage in this period.").foregroundStyle(Ink.muted)
                    .frame(maxWidth: .infinity).frame(height: 145)
            }
            if let selected, let point = bars.first(where: { $0.date == selected }) {
                Text("\(tick(selected))   ·   \(point.amount.input.formatted()) input    \(point.amount.output.formatted()) output    \(point.amount.total.formatted()) total")
                    .font(.caption.monospacedDigit()).foregroundStyle(Ink.muted)
            } else {
                Text(summary.undated > 0 ? "\(summary.undated.formatted()) undated tokens are included in totals only." : "Local time  ·  Hover over a bar for exact counts.")
                    .font(.caption).foregroundStyle(Ink.muted)
            }
        }.panel()
    }

    private func legend(_ title: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(title).font(.caption).foregroundStyle(Ink.muted)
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
