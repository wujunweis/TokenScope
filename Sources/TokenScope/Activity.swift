import SwiftUI
import UsageCore

extension Metric {
    var tone: Color {
        switch self {
        case .total: return Ink.accent
        case .input: return Color(red: 0.16, green: 0.38, blue: 0.77)
        case .output: return Color(red: 0.77, green: 0.33, blue: 0.06)
        case .cached: return Color(red: 0.44, green: 0.31, blue: 0.73)
        }
    }
    var glow: Color {
        switch self {
        case .total: return Ink.mint
        case .input: return Color(red: 0.41, green: 0.77, blue: 1)
        case .output: return Color(red: 1, green: 0.68, blue: 0.36)
        case .cached: return Color(red: 0.78, green: 0.69, blue: 1)
        }
    }
    var icon: String {
        switch self {
        case .total: return "sum"
        case .input: return "arrow.down.left"
        case .output: return "arrow.up.right"
        case .cached: return "bolt.fill"
        }
    }
}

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
    @AppStorage("activity.columns") private var columns = false
    @State private var hovered: Int?
    private var series: Series { Series(summary, metric: metric) }
    private var tint: Color { metric.glow }

    private func label(_ i: Int) -> String {
        let date = summary.bins[i].date
        switch period {
        case .today: return date.formatted(.dateTime.hour())
        case .all: return date.formatted(.dateTime.month(.abbreviated).year(.twoDigits))
        default: return date.formatted(.dateTime.month(.abbreviated).day())
        }
    }

    private func toggle(_ bars: Bool) -> some View {
        Button { columns = bars } label: {
            Image(systemName: bars ? "chart.bar.fill" : "chart.xyaxis.line")
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 32, height: 24)
                .foregroundStyle(columns == bars ? Ink.sidebar : .white.opacity(0.76))
                .background(columns == bars ? tint : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).help(bars ? "Bar chart" : "Line chart")
        .accessibilityLabel(bars ? "Bar chart" : "Line chart")
        .accessibilityValue(columns == bars ? "Selected" : "Available")
    }

    var body: some View {
        let data = series
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 11) {
                Text("Token activity").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                Text(metric.rawValue).font(.system(size: 11, weight: .semibold)).foregroundStyle(tint)
                    .padding(.horizontal, 9).padding(.vertical, 4).background(tint.opacity(0.12),in: Capsule())
                Spacer()
                if let peak = data.peak {
                    Text("Peak  \(data.values[peak].short)  ·  \(label(peak))")
                        .font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(.white.opacity(0.80))
                }
                HStack(spacing: 1) { toggle(false); toggle(true) }
                    .padding(3).background(.white.opacity(0.10),in: RoundedRectangle(cornerRadius: 8))
            }
            if data.peak == nil {
                Text(summary.undated > 0 ? "Only undated records are available." : "No \(metric.rawValue.lowercased()) recorded in this period.")
                    .font(.callout).foregroundStyle(.white.opacity(0.78)).frame(maxWidth: .infinity).frame(height: 174)
            } else {
                plot(data)
            }
            HStack(spacing: 5) {
                Image(systemName: "clock")
                Text(summary.undated > 0 ? "\(summary.undated.formatted()) undated tokens included in totals only." : "Local time")
                Spacer()
                if let i = hovered, data.values.indices.contains(i) {
                    Text("\(label(i))   ·   \(data.values[i].formatted()) \(metric.rawValue.lowercased())")
                        .monospacedDigit().foregroundStyle(tint)
                } else {
                    Text("Select a metric above to change the scale")
                }
            }.font(.caption).foregroundStyle(.white.opacity(0.72))
        }.padding(.horizontal, 21).padding(.vertical, 17)
        .background(LinearGradient(colors: [Color(red: 0.076, green: 0.16, blue: 0.21),
              Color(red: 0.076,green: 0.143,blue: 0.21), Color(red: 0.063,green: 0.12,blue: 0.175)],
              startPoint: .topLeading,endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 17))
        .onChange(of: period) { _, _ in hovered = nil }
    }

    private func plot(_ data: Series) -> some View {
        GeometryReader { geometry in
            let width = geometry.size.width - 49
            let height = geometry.size.height - 32
            let stride = width / CGFloat(max(data.slots, 1))
            let points = data.values.enumerated().map { i,value in
                CGPoint(x: (CGFloat(i) + 0.5) * stride, y: height * (1 - CGFloat(value) / CGFloat(data.ceiling)))
            }
            ZStack(alignment: .topLeading) {
                ForEach(0...4, id: \.self) { n in
                    let y = CGFloat(n) * height / 4
                    Text(Int64(data.ceiling * Double(4-n) / 4).short)
                        .font(.system(size: 10, weight: .medium)).monospacedDigit().foregroundStyle(.white.opacity(0.64))
                        .frame(width: 40,alignment: .trailing).position(x: 20, y: y + 7)
                    Path { p in
                        p.move(to: CGPoint(x: 49, y: y + 7))
                        p.addLine(to: CGPoint(x: width + 49, y: y + 7))
                    }.stroke(.white.opacity(n == 4 ? 0.26 : 0.13),style: StrokeStyle(lineWidth: 0.75,dash: n == 4 ? [] : [3,4]))
                }
                ForEach(data.ticks(limit: min(8, Int(width/66))), id: \.self) { i in
                    let x = (CGFloat(i)+0.5)*stride
                    Text(label(i)).font(.system(size: 10,weight: .medium))
                        .foregroundStyle(hovered == i ? tint : .white.opacity(0.72))
                        .position(x: 49 + min(width - 20,max(20,x)), y: height + 24)
                }
                ZStack(alignment: .topLeading) {
                    Canvas { ctx,_ in
                        guard let first = points.first, let last = points.last else { return }
                        if columns {
                            let barWidth = min(56, stride * 0.60)
                            for (i,p) in points.enumerated() where data.values[i] > 0 {
                                let box = CGRect(x: p.x - barWidth/2, y: p.y, width: barWidth, height: height - p.y)
                                ctx.fill(Path(roundedRect: box, cornerRadius: min(6, barWidth/4)),
                                    with: .linearGradient(Gradient(colors: [tint, tint.opacity(0.40)]),
                                        startPoint: p, endPoint: CGPoint(x: p.x,y: height)))
                            }
                        } else {
                            let line = curve(points)
                            var area = line
                            area.addLine(to: CGPoint(x: last.x, y: height))
                            area.addLine(to: CGPoint(x: first.x, y: height))
                            area.closeSubpath()
                            ctx.fill(area, with: .linearGradient(Gradient(colors: [tint.opacity(0.35),tint.opacity(0.01)]),
                                      startPoint: .zero, endPoint: CGPoint(x: 0,y: height)))
                            ctx.stroke(line, with: .color(tint), style: StrokeStyle(lineWidth: 2.6,lineCap: .round))
                        }
                        for (i,p) in points.enumerated() {
                            let highlight = i == (hovered ?? data.peak)
                            guard highlight || (!columns && points.count <= 14) else { continue }
                            if highlight {
                                var guide = Path()
                                guide.move(to: CGPoint(x:p.x,y:0))
                                guide.addLine(to: CGPoint(x:p.x,y:height))
                                ctx.stroke(guide,with:.color(tint.opacity(0.5)),style: StrokeStyle(lineWidth:1,dash:[3,3]))
                                ctx.fill(Path(ellipseIn:CGRect(x:p.x-10,y:p.y-10,width:20,height:20)),with:.color(tint.opacity(0.2)))
                            }
                            let r: CGFloat = highlight ? 5 : 3.3
                            let dot = Path(ellipseIn:CGRect(x:p.x-r,y:p.y-r,width:r*2,height:r*2))
                            ctx.fill(dot,with:.color(highlight ? tint : Ink.sidebar))
                            ctx.stroke(dot,with:.color(highlight ? .white : tint),lineWidth:1.7)
                        }
                    }.allowsHitTesting(false)
                    if let i = hovered, points.indices.contains(i) {
                        let x = points[i].x
                        let amount = summary.bins[i].amount
                        VStack(alignment: .leading,spacing: 5) {
                            Text(label(i)).font(.caption.weight(.bold)).foregroundStyle(Ink.muted)
                            ForEach(Metric.allCases, id: \.self) { m in
                                HStack {
                                    Text(m.rawValue)
                                    Spacer()
                                    Text(m.value(amount).formatted()).monospacedDigit().fontWeight(.semibold)
                                }.foregroundStyle(metric == m ? m.tone : Ink.text)
                            }
                        }.font(.system(size: 11)).padding(12).frame(width: 206)
                        .background(.white, in: RoundedRectangle(cornerRadius: 12))
                        .shadow(color: .black.opacity(0.16),radius: 9,y: 5)
                        .position(x: x > width/2 ? x - 120 : x + 120,y: height/2)
                        .allowsHitTesting(false)
                    }
                }
                .frame(width: width,height: height).contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let point):
                        let index = Int(point.x / max(0.01, stride))
                        hovered = points.indices.contains(index) ? index : nil
                    case .ended: hovered = nil
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(metric.rawValue)
                .accessibilityValue(data.values.indices.map { "\(label($0)) \(data.values[$0].formatted())" }.joined(separator: ", "))
                .offset(x:49,y:7)
            }
        }.frame(height:174)
    }
}
