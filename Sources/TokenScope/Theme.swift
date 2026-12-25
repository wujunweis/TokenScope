import SwiftUI
import UsageCore

enum Ink {
    static let page = rgb(0xF8F9FF)
    static let sidebar = rgb(0xF1F5FD)
    static let line = rgb(0xDFE5F1)
    static let text = rgb(0x14213B)
    static let muted = rgb(0x58667E)
    static let accent = rgb(0x004AC6)
    static let blue = rgb(0x2563EB)
    static let indigo = rgb(0x4353C3)
    static let periwinkle = rgb(0x7C8CFF)
    static let selection = rgb(0xE5EEFF)
    static let track = rgb(0xEAF0FA)
    static let success = rgb(0x15803D)
    static let warning = rgb(0xB45309)

    static func rgb(_ hex: Int) -> Color {
        Color(red: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255,
              blue: Double(hex & 255) / 255)
    }
}

extension View {
    func surface(radius: CGFloat = 16, edge: Color = Ink.line) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(Color.white, in: shape)
            .overlay(shape.strokeBorder(edge, lineWidth: 1))
            .shadow(color: Ink.text.opacity(0.035), radius: 6, y: 2)
    }

    func panel() -> some View { padding(18).surface() }

    func sectionTitle() -> some View {
        font(.system(size: 16, weight: .semibold)).foregroundStyle(Ink.text)
    }
}

struct SourceMark: View {
    let name: String
    let models: Bool

    private var symbol: String {
        if models { return "cube" }
        switch Source(rawValue: name) {
        case .codex: return "terminal"
        case .claude: return "asterisk"
        case .gemini: return "sparkles"
        case .kiro: return "bolt"
        case .antigravity: return "paperplane"
        case .cursor: return "cursorarrow"
        case .vscode: return "chevron.left.forwardslash.chevron.right"
        case .codebuddy: return "bubble.left"
        case .trae: return "square.stack"
        case .more: return "arrow.forward"
        case .openCode: return "command"
        default: return "square.and.arrow.down"
        }
    }

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(models ? Ink.indigo : Ink.accent)
            .frame(width: 26, height: 26)
            .background(models ? Ink.indigo.opacity(0.09) : Ink.selection, in: RoundedRectangle(cornerRadius: 7))
            .accessibilityHidden(true)
    }
}

extension Metric {
    var tone: Color {
        switch self {
        case .total: return Ink.blue
        case .input: return Ink.rgb(0x00877A)
        case .output: return Ink.rgb(0xE36B14)
        case .cached: return Ink.rgb(0x8654DD)
        }
    }

    var labelColor: Color {
        switch self {
        case .total: return Ink.accent
        case .input: return Ink.rgb(0x00695F)
        case .output: return Ink.rgb(0xAD4708)
        case .cached: return Ink.rgb(0x6D35BD)
        }
    }
}

extension TokenValue {
    var display: String {
        guard priced > 0 else { return "—" }
        let amount = usd < 0.01 ? "<$0.01" : usd.formatted(.currency(code: "USD").locale(Locale(identifier: "en_US")))
        return amount + (unpriced > 0 ? "*" : "")
    }

    func detail(model: String? = nil) -> String {
        guard priced > 0 else { return "No verified rate for this model. Excluded from estimated value." }
        var text = "Estimated USD at standard API rates for \(priced.formatted()) tokens."
        if unpriced > 0 { text += " \(unpriced.formatted()) tokens have no verified rate." }
        if let model, let rate = TokenRate.lookup(model) {
            text += "\nPer million tokens · Input $\(rate.input) · Cache read $\(rate.read) · Output $\(rate.output)"
        }
        return text
    }
}

struct ValueLabel: View {
    let estimate: TokenValue
    var model: String? = nil

    var body: some View {
        Text(estimate.display).fontWeight(.semibold).monospacedDigit()
            .foregroundStyle(estimate.priced > 0 ? Ink.success : Ink.muted)
            .lineLimit(1).minimumScaleFactor(0.8)
            .help(estimate.detail(model: model))
    }
}

struct Breakdown: View {
    let amount: Amount
    private var detail: String {
        "Uncached input \((amount.input - amount.cached).formatted()) · Cache reads \(amount.cached.formatted()) · Output \(amount.output.formatted())"
    }

    var body: some View {
        GeometryReader { geo in
            let unit = geo.size.width / CGFloat(max(1, amount.total))
            HStack(spacing: 0) {
                Rectangle().fill(Metric.input.tone).frame(width: unit * CGFloat(amount.input - amount.cached))
                Rectangle().fill(Metric.cached.tone).frame(width: unit * CGFloat(amount.cached))
                Rectangle().fill(Metric.output.tone).frame(width: unit * CGFloat(amount.output))
            }.clipShape(Capsule())
        }.frame(height: 7).padding(.vertical, 8).contentShape(Rectangle())
            .help(detail).accessibilityElement().accessibilityLabel(detail)
    }
}
