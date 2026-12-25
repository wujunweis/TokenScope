import SwiftUI
import UsageCore

private func curve(_ points: [CGPoint]) -> Path {
    Path { p in
        guard let first = points.first else { return }
        p.move(to: first)
        for (left, right) in zip(points, points.dropFirst()) {
            let dx = (right.x - left.x) * 0.38
            p.addCurve(to: right, control1: CGPoint(x: left.x + dx, y: left.y),
                       control2: CGPoint(x: right.x - dx, y: right.y))
        }
    }
}

struct Sparkline: View {
    let series: Series
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width / CGFloat(max(1, series.values.count - 1))
            let h = proxy.size.height
            let points = series.values.enumerated().map { i,v in
                CGPoint(x: CGFloat(i) * w, y: h * (1 - CGFloat(v) / CGFloat(series.ceiling)))
            }
            curve(points).stroke(color, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
        }.frame(width: 44, height: 19).accessibilityHidden(true)
    }
}

struct Activity: View {
    let summary: Summary
    let period: Period
    let metric: Metric
    @Binding var comparing: Bool
    @AppStorage("activity.columns") private var columns = false
    @State private var hovered: Int?

    private func label(_ i: Int) -> String {
        let date = summary.bins[i].date
        switch period {
        case .today: return date.formatted(.dateTime.hour())
        case .all: return date.formatted(.dateTime.month(.abbreviated).year(.twoDigits))
        default: return date.formatted(.dateTime.month(.abbreviated).day())
        }
    }

    private var subtitle: String {
        guard let start = summary.bins.first?.date, let end = summary.bins.last?.date else { return "" }
        switch period {
        case .today: return "Hourly  ·  " + start.formatted(.dateTime.month().day())
        case .all: return "Monthly  ·  " + start.formatted(.dateTime.month().year()) + " – " + end.formatted(.dateTime.month().year())
        default: return "Daily  ·  " + start.formatted(.dateTime.month().day()) + " – " + end.formatted(.dateTime.month().day())
        }
    }

    private func toggle(_ bars: Bool) -> some View {
        let selected = !comparing && columns == bars
        return Button { comparing = false; columns = bars } label: {
            HStack(spacing: 5) {
                Image(systemName: bars ? "chart.bar.fill" : "chart.xyaxis.line")
                Text(bars ? "Bar" : "Line")
            }.font(.system(size: 12, weight: .medium))
                .frame(width: 60, height: 26)
                .foregroundStyle(selected ? metric.labelColor : Ink.muted)
                .background(selected ? Color.white : .clear, in: RoundedRectangle(cornerRadius: 6))
                .shadow(color: Ink.text.opacity(selected ? 0.09 : 0), radius: 2, y: 1)
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(bars ? "Bar chart" : "Line chart")
            .accessibilityAddTraits(selected ? .isSelected : [])
    }

    var body: some View {
        let data = Series(summary, metric: comparing ? .total : metric)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                HStack(spacing: 7) {
                    if !comparing { Circle().fill(metric.tone).frame(width: 9, height: 9) }
                    Text(comparing ? "Token trends" : metric.rawValue).sectionTitle()
                }
                Text(comparing ? "100% = each metric’s peak" : subtitle).font(.system(size: 12)).foregroundStyle(Ink.muted)
                    .lineLimit(1).minimumScaleFactor(0.85).help("Local time")
                Spacer()
                HStack(spacing: 2) {
                    toggle(false)
                    toggle(true)
                    Button { comparing = true } label: {
                        Text("Compare").font(.system(size: 12, weight: .medium))
                            .frame(width: 69, height: 26)
                            .foregroundStyle(comparing ? Ink.accent : Ink.muted)
                            .background(comparing ? Color.white : .clear, in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(comparing ? .isSelected : [])
                }
                    .padding(3).background(Ink.track, in: RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Ink.line))
            }
            if let peak = data.peak {
                plot(data, peak: peak)
            } else {
                Text("No dated readings for this metric.")
                    .foregroundStyle(Ink.muted).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if summary.undated > 0 {
                Text("\(summary.undated.formatted()) undated tokens included in totals only.")
                    .font(.caption).foregroundStyle(Ink.muted)
            }
        }.padding(.horizontal, 20).padding(.vertical, 16).surface()
            .onChange(of: period) { _, _ in hovered = nil }
            .onChange(of: metric) { _, _ in hovered = nil }
    }

    private func plot(_ data: Series, peak: Int) -> some View {
        GeometryReader { geometry in
            let left: CGFloat = 49
            let top: CGFloat = comparing ? 13 : 32
            let width = max(1, geometry.size.width - left - 9)
            let height = max(1, geometry.size.height - top - 29)
            let stride = width / CGFloat(max(data.slots, 1))
            let points = data.values.enumerated().map { i, value in
                CGPoint(x: left + (CGFloat(i) + 0.5) * stride, y: top + height * (1 - CGFloat(value) / CGFloat(data.ceiling)))
            }
            let selection = hovered.flatMap { points.indices.contains($0) ? $0 : nil }
            let active = selection ?? peak
            ZStack(alignment: .topLeading) {
                ForEach(0...4, id: \.self) { n in
                    let y = top + CGFloat(n) * height / 4
                    Text(comparing ? "\((4 - n) * 25)%" : Int64(data.ceiling * Double(4-n) / 4).short)
                        .font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.muted)
                        .frame(width: 44, alignment: .trailing).position(x: 17, y: y)
                    Path { p in
                        p.move(to: CGPoint(x: left, y: y))
                        p.addLine(to: CGPoint(x: width + left, y: y))
                    }.stroke(Ink.line, style: StrokeStyle(lineWidth: 1, dash: n == 4 ? [] : [3, 4]))
                }
                ForEach(data.ticks(limit: min(8, Int(width / 72))), id: \.self) { i in
                    let x = min(width - 22, max(22, (CGFloat(i) + 0.5) * stride))
                    Text(label(i)).font(.system(size: 11, weight: i == active ? .semibold : .regular))
                        .foregroundStyle(i == active ? (comparing ? Ink.accent : metric.labelColor) : Ink.muted)
                        .position(x: left + x, y: top + height + 19)
                }
                Canvas { ctx, _ in
                    let bottom = top + height
                    if comparing {
                        drawComparison(in: &ctx, points: points, bottom: bottom, height: height, active: active)
                    } else if columns {
                        let bw = min(45, stride * 0.48)
                        for (i, p) in points.enumerated() where data.values[i] > 0 {
                            let box = CGRect(x: p.x - bw/2, y: p.y, width: bw, height: bottom - p.y)
                            let bar = Path(roundedRect: box, cornerRadius: min(6, bw/4))
                            let colors = i == active ? [metric.tone, metric.labelColor] : [metric.tone.opacity(0.74), metric.tone.opacity(0.40)]
                            ctx.fill(bar, with: .linearGradient(Gradient(colors: colors), startPoint: p,
                                                              endPoint: CGPoint(x: p.x, y: bottom)))
                        }
                    } else if let first = points.first, let last = points.last {
                        let line = curve(points)
                        var area = line
                        area.addLine(to: CGPoint(x: last.x, y: bottom))
                        area.addLine(to: CGPoint(x: first.x, y: bottom))
                        area.closeSubpath()
                        ctx.fill(area, with: .linearGradient(Gradient(colors: [metric.tone.opacity(0.19), metric.tone.opacity(0.006)]),
                                  startPoint: points[peak], endPoint: CGPoint(x: points[peak].x, y: bottom)))
                        ctx.stroke(line, with: .color(metric.tone), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                    }
                    let point = points[active]
                    if !columns && !comparing {
                        var guide = Path()
                        guide.move(to: point)
                        guide.addLine(to: CGPoint(x: point.x, y: bottom))
                        ctx.stroke(guide, with: .color(metric.tone.opacity(0.52)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        ctx.fill(Path(ellipseIn: CGRect(x: point.x-10, y: point.y-10, width: 20, height: 20)),
                                 with: .color(metric.tone.opacity(0.13)))
                        let dot = Path(ellipseIn: CGRect(x: point.x-5, y: point.y-5, width: 10, height: 10))
                        ctx.fill(dot, with: .color(metric.tone))
                        ctx.stroke(dot, with: .color(.white), lineWidth: 2)
                    }
                }.allowsHitTesting(false)
                if let i = selection {
                    tooltip(i).position(x: points[i].x > left + width/2 ? points[i].x - 135 : points[i].x + 135,
                                        y: top + height/2)
                } else if !comparing {
                    HStack(spacing: 6) {
                        Text(label(peak)).foregroundStyle(Ink.muted)
                        Text(data.values[peak].short).fontWeight(.semibold).foregroundStyle(Ink.text)
                    }.font(.system(size: 11)).monospacedDigit().padding(.horizontal, 9).padding(.vertical, 5)
                        .surface(radius: 7)
                        .position(x: min(left + width - 60, max(left + 60, points[peak].x)), y: points[peak].y - 22)
                        .accessibilityLabel("Peak \(label(peak)) \(data.values[peak])")
                }
            }.contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let point):
                    let index = Int(floor((point.x - left) / stride))
                    hovered = point.y >= top - 9 && point.y <= top + height && points.indices.contains(index) ? index : nil
                case .ended: hovered = nil
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(comparing ? "Compare token metrics" : metric.rawValue)
            .accessibilityValue(data.values.indices.map { index in
                let amount = summary.bins[index].amount
                let metrics = comparing ? Metric.allCases : [metric]
                return label(index) + " " + metrics.map { $0.rawValue + " " + $0.value(amount).formatted() }.joined(separator: ", ")
            }.joined(separator: ". "))
        }
    }

    private func drawComparison(in ctx: inout GraphicsContext, points: [CGPoint], bottom: CGFloat,
                                height: CGFloat, active: Int) {
        var guide = Path()
        guide.move(to: CGPoint(x: points[active].x, y: bottom - height))
        guide.addLine(to: CGPoint(x: points[active].x, y: bottom))
        ctx.stroke(guide, with: .color(Ink.muted.opacity(0.45)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        for item in Metric.allCases {
            let values = points.indices.map { item.value(summary.bins[$0].amount) }
            guard let high = values.max(), high > 0 else { continue }
            let path = points.indices.map { i in
                CGPoint(x: points[i].x, y: bottom - height * CGFloat(values[i]) / CGFloat(high))
            }
            let dash: [CGFloat] = item == .input ? [7, 5] : item == .cached ? [2, 5] : []
            ctx.stroke(curve(path), with: .color(item.tone),
                       style: StrokeStyle(lineWidth: item == .total ? 3 : 2, lineCap: .round, dash: dash))
            let pt = path[active]
            let dot = Path(ellipseIn: CGRect(x: pt.x-4, y: pt.y-4, width: 8, height: 8))
            ctx.fill(dot, with: .color(item.tone))
            ctx.stroke(dot, with: .color(.white), lineWidth: 1.5)
        }
    }

    private func tooltip(_ i: Int) -> some View {
        let amount = summary.bins[i].amount
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(label(i)).fontWeight(.semibold)
                Spacer()
                Text("Est.").foregroundStyle(Ink.muted)
                ValueLabel(estimate: summary.binValues[i])
            }
            ForEach(Metric.allCases, id: \.self) { m in
                HStack {
                    HStack(spacing: 5) {
                        Circle().fill(m.tone).frame(width: 6, height: 6)
                        Text(m.rawValue).fontWeight(.medium)
                    }.foregroundStyle(m.labelColor).padding(.horizontal, 7).padding(.vertical, 3)
                        .background(m.tone.opacity(0.10), in: Capsule())
                    Spacer()
                    Text(m.value(amount).formatted()).monospacedDigit().fontWeight(.semibold)
                }
            }
        }.font(.system(size: 11)).padding(12).frame(width: 234).surface(radius: 12)
            .shadow(color: Ink.text.opacity(0.09), radius: 9, y: 5).allowsHitTesting(false)
    }
}
