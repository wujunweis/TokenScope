import SwiftUI
import UsageCore

private enum Page: String, CaseIterable {
    case overview = "Overview", apps = "Applications", models = "Models", coverage = "Coverage"
    var symbol: String {
        switch self {
        case .overview: return "rectangle.split.2x1.fill"
        case .apps: return "square.grid.3x3"
        case .models: return "cube"
        case .coverage: return "antenna.radiowaves.left.and.right"
        }
    }
}

struct Dashboard: View {
    @ObservedObject var monitor: Monitor
    @State private var page = Page.overview
    @State private var metric = Metric.total
    @AppStorage("activity.comparing") private var comparing = true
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
                        Image(systemName: "waveform.path.ecg").font(.system(size: 40)).foregroundStyle(Ink.accent)
                        Text("Indexing local usage").font(.title2.weight(.semibold))
                        ProgressView(value: monitor.progress).frame(width: 290).tint(Ink.accent)
                        Text("\(Int(monitor.progress * 100))%  ·  The first scan includes historical sessions.")
                            .foregroundStyle(Ink.muted)
                    }
                    Spacer()
                } else {
                    GeometryReader { geometry in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 16) {
                                if page == .coverage { coverage }
                                else {
                                    metrics
                                    if page == .overview {
                                        Activity(summary: summary, period: monitor.period, metric: metric, comparing: $comparing)
                                            .frame(height: min(440, max(260, geometry.size.height * 0.48)))
                                    }
                                    ranking
                                }
                            }.padding(.horizontal, 24).padding(.vertical, 5)
                        }
                    }
                }
                footer
            }
        }
        .frame(minWidth: 890, minHeight: 615)
        .background(LinearGradient(colors: [Ink.page, Ink.page, Ink.rgb(0xEDF2FF), Ink.rgb(0xE9E6FD)],
            startPoint: .topLeading, endPoint: .bottomTrailing))
        .foregroundStyle(Ink.text).tint(Ink.accent)
        .preferredColorScheme(.light)
        .ignoresSafeArea(.container, edges: .top)
        .alert("TokenScope", isPresented: Binding(get: { monitor.alert != nil }, set: { _ in monitor.alert = nil })) {
            Button("OK", role: .cancel) {}
        } message: { Text(monitor.alert ?? "") }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 41, height: 41)
                    .accessibilityHidden(true)
                Text("TokenScope").font(.system(size: 17, weight: .bold)).tracking(-0.45)
            }.padding(.leading, 4).padding(.bottom, 15)
            ForEach(Page.allCases, id: \.self) { p in
                let selected = page == p
                Button { page = p } label: {
                    HStack(spacing: 10) {
                        Image(systemName: p.symbol).font(.system(size: 14)).frame(width: 18)
                        Text(p.rawValue).font(.system(size: 13, weight: selected ? .semibold : .medium))
                        Spacer()
                    }
                    .padding(.horizontal, 12).frame(height: 38)
                    .foregroundStyle(selected ? Ink.accent : Ink.muted)
                    .background(selected ? Color.white : .clear, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? Ink.line : .clear))
                    .shadow(color: Ink.indigo.opacity(selected ? 0.06 : 0), radius: 3, y: 2)
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer()
            VStack(alignment: .leading, spacing: 15) {
                Label("Local only", systemImage: "lock.shield")
                    .foregroundStyle(Ink.indigo).fontWeight(.medium)
                    .help("Usage stays on this Mac.")
                Divider()
                HStack {
                    Text("Launch at login")
                    Spacer()
                    Toggle("Launch at login", isOn: Binding(get: { monitor.login }, set: { monitor.toggleLogin($0) }))
                        .labelsHidden().toggleStyle(.switch).controlSize(.small).tint(Ink.blue)
                }
                Button { NSApp.terminate(nil) } label: { Label("Quit TokenScope", systemImage: "power") }
                    .buttonStyle(.plain)
            }.font(.system(size: 12)).foregroundStyle(Ink.muted).padding(.horizontal, 10).padding(.bottom, 22)
        }
        .padding(.horizontal, 13).padding(.top, 35)
        .frame(width: 194).frame(maxHeight: .infinity)
        .background(LinearGradient(colors: [Ink.sidebar, Ink.rgb(0xEEF2FC), Ink.rgb(0xE4E5FA)],
                                   startPoint: .top, endPoint: .bottom))
        .overlay(alignment: .trailing) { Rectangle().fill(Ink.line).frame(width: 1) }
    }

    private func tool(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium))
                .frame(width: 33, height: 33).surface(radius: 9).contentShape(Rectangle())
        }.buttonStyle(.plain).help(title).accessibilityLabel(title)
    }

    private var top: some View {
        HStack(spacing: 8) {
            Text(page.rawValue).font(.system(size: 24, weight: .semibold)).tracking(-0.6)
            Spacer()
            if page != .coverage {
                HStack(spacing: 2) {
                    ForEach(Period.allCases) { period in
                        let selected = monitor.period == period
                        Button { monitor.period = period } label: {
                            Text(period.rawValue).font(.system(size: 12, weight: selected ? .semibold : .medium))
                                .foregroundStyle(selected ? Ink.text : Ink.muted)
                                .frame(width: 65, height: 27)
                                .background(selected ? Color.white : .clear, in: RoundedRectangle(cornerRadius: 7))
                                .shadow(color: Ink.text.opacity(selected ? 0.09 : 0), radius: 2, y: 1)
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }.padding(3).background(Ink.track, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Ink.line)).padding(.trailing, 5)
                tool("square.and.arrow.up", "Export application totals to CSV") { monitor.exportReport() }
                    .disabled(summary.count == 0)
            }
            tool("arrow.clockwise", "Refresh usage") { monitor.refresh() }.disabled(monitor.busy)
        }.padding(.horizontal, 24).padding(.top, 39).padding(.bottom, 14)
    }

    private var metrics: some View {
        HStack(spacing: 12) {
            ForEach(Metric.allCases, id: \.self) { item in
                let selected = page == .overview && (comparing || metric == item)
                let value = item.value(summary.total)
                Button {
                    metric = item
                    comparing = false
                    page = .overview
                } label: {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(item.rawValue).font(.system(size: 12, weight: .medium))
                                .foregroundStyle(item.labelColor)
                            Spacer()
                            if selected { Circle().fill(item.tone).frame(width: 7, height: 7) }
                        }
                        HStack(spacing: 6) {
                            Text(summary.count > 0 ? value.short : "—")
                                .font(.system(size: 25, weight: .semibold)).tracking(-0.5).monospacedDigit()
                                .lineLimit(1).minimumScaleFactor(0.7)
                            Spacer(minLength: 0)
                            Sparkline(series: Series(summary, metric: item), color: item.tone)
                        }
                    }.padding(.horizontal, 15).padding(.vertical, 14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .surface(radius: 13, edge: selected ? item.tone : Ink.line)
                        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .strokeBorder(selected ? item.tone : .clear, lineWidth: 1.6))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).help("Plot " + item.rawValue.lowercased() + " · " + value.formatted())
                .accessibilityLabel(item.rawValue).accessibilityValue(value.formatted())
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private var ranking: some View {
        let models = page == .models
        let estimates = models ? summary.modelValues : summary.appValues
        let sorted = (models ? summary.models : summary.apps).sorted {
            $0.value.total == $1.value.total ? $0.key < $1.key : $0.value.total > $1.value.total
        }
        let rows = Array(sorted.prefix(page == .overview ? 4 : sorted.count))
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(models ? "Usage by model" : "Usage by application").sectionTitle()
                if !rows.isEmpty {
                    HStack(spacing: 5) {
                        Text("Est. value").foregroundStyle(Ink.muted)
                        ValueLabel(estimate: summary.value)
                    }.font(.system(size: 12))
                }
                Spacer()
                if page == .overview && !rows.isEmpty {
                    Button { page = .apps } label: {
                        HStack(spacing: 5) {
                            Text("View all")
                            Image(systemName: "arrow.right").font(.caption)
                        }
                    }.buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.accent)
                }
            }
            if rows.isEmpty {
                Button("No measured activity. View coverage") { page = .coverage }
                    .buttonStyle(.plain).foregroundStyle(Ink.accent).frame(maxWidth: .infinity).panel()
            } else {
                VStack(spacing: 0) {
                    HStack(spacing: 10) {
                        Text(models ? "Model" : "Application").frame(width: 160, alignment: .leading)
                        Text("Share").frame(width: 50, alignment: .trailing)
                        ForEach(["Input", "Output", "Total"], id: \.self) { name in
                            Text(name).frame(width: 62, alignment: .trailing)
                        }
                        Text("Token value").frame(width: 90, alignment: .trailing)
                        Text("Breakdown").frame(maxWidth: .infinity, alignment: .leading)
                    }.font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.muted)
                        .padding(.horizontal, 16).frame(height: 33).background(Ink.sidebar)
                    ForEach(rows.indices, id: \.self) { i in
                        let row = rows[i]
                        let fraction = Double(row.value.total) / Double(max(1, summary.total.total))
                        Rectangle().fill(Ink.line).frame(height: 1)
                        HStack(spacing: 10) {
                            HStack(spacing: 9) {
                                SourceMark(name: row.key, models: models)
                                Text(row.key).lineLimit(1).help(row.key).fontWeight(.medium)
                            }.frame(width: 160, alignment: .leading)
                            Text(fraction.formatted(.percent.precision(.fractionLength(1))))
                                .foregroundStyle(Ink.muted).frame(width: 50, alignment: .trailing)
                            number(row.value.input)
                            number(row.value.output)
                            number(row.value.total).fontWeight(.semibold)
                            ValueLabel(estimate: estimates[row.key] ?? TokenValue(), model: models ? row.key : nil)
                                .frame(width: 90, alignment: .trailing)
                            Breakdown(amount: row.value)
                        }.font(.system(size: 12)).monospacedDigit().frame(height: 46).padding(.horizontal, 16)
                    }
                }.clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous)).surface(radius: 13)
                HStack(spacing: 10) {
                    Text(summary.value.unpriced > 0 ? "USD estimate · * Partial · — No rate" : "Estimated USD at standard API rates")
                        .foregroundStyle(Ink.muted)
                    Spacer()
                    ForEach([Metric.input, .cached, .output], id: \.self) { m in
                        HStack(spacing: 4) {
                            Circle().fill(m.tone).frame(width: 7, height: 7)
                            Text(m == .input ? "Uncached input" : m.rawValue).foregroundStyle(Ink.muted)
                        }
                    }
                }.font(.system(size: 11))
            }
        }
    }

    private func number(_ value: Int64) -> some View {
        Text(value.short).help(value.formatted()).frame(width: 62, alignment: .trailing)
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
                            Text(h.status).fontWeight(.semibold).foregroundStyle(h.failed > 0 ? Ink.warning : h.records > 0 ? Ink.success : Ink.muted)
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
            Circle().fill(monitor.busy ? Ink.warning : Ink.success).frame(width: 6, height: 6)
            Text(monitor.busy ? "Reading local counters…" : "Updated \(monitor.snapshot.timestamp.formatted(date: .omitted, time: .standard))")
            Spacer()
            Button("\(measured) sources measured  ·  View coverage") { page = .coverage }
                .buttonStyle(.plain).foregroundStyle(Ink.accent)
        }.font(.system(size: 11)).foregroundStyle(Ink.muted).padding(.horizontal, 24).padding(.vertical, 13)
    }
}
