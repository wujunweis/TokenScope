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
