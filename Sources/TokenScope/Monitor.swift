import AppKit
import SwiftUI
import UsageCore
import ServiceManagement
import UniformTypeIdentifiers

extension Int64 {
    var short: String {
        for (scale, symbol) in [(1e9, "B"), (1e6, "M"), (1e3, "K")] where Double(self) >= scale {
            let n = Double(self) / scale
            return String(format: n >= 100 ? "%.0f%@" : (n >= 10 ? "%.1f%@" : "%.2f%@"), n, symbol)
        }
        return formatted()
    }
}

final class Monitor: ObservableObject {
    @Published var snapshot = Snapshot.empty
    @Published var period = Period.week { didSet { update() } }
    @Published var summary = Summary(.empty, period: .week)
    @Published var busy = false
    @Published var progress = 0.0
    @Published var login = SMAppService.mainApp.status == .enabled
    @Published var alert: String?
    private let queue = DispatchQueue(label: "TokenScope.Usage", qos: .utility)
    private let index = UsageIndex()
    var onRefresh: ((Int64) -> Void)?
    var ready: Bool { snapshot.timestamp != .distantPast }

    func update() { summary = Summary(snapshot, period: period) }

    func refresh() {
        guard !busy else { return }
        busy = true
        progress = 0
        queue.async { [self] in
            let result = index.scan { done, count in
                DispatchQueue.main.async { self.progress = Double(done) / Double(max(1, count)) }
            }
            let today = Summary(result, period: .today).total.total
            DispatchQueue.main.async {
                self.snapshot = result
                self.update()
                self.busy = false
                self.onRefresh?(today)
            }
        }
    }

    func exportReport() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "TokenScope-\(period.rawValue).csv"
        let data = summary.csv
        if panel.runModal() == .OK, let url = panel.url {
            do { try data.write(to: url, atomically: true, encoding: .utf8) }
            catch { alert = error.localizedDescription }
        }
    }

    func toggleLogin(_ newValue: Bool) {
        do {
            if newValue { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            if SMAppService.mainApp.status == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
            }
        } catch { alert = error.localizedDescription }
        login = SMAppService.mainApp.status == .enabled
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let monitor = Monitor()
    private var window: NSWindow!
    private var item: NSStatusItem!
    private var timer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "chart.bar.fill", accessibilityDescription: "TokenScope")
            button.imagePosition = .imageLeading
            button.title = " …"
            button.toolTip = "TokenScope · Indexing local usage"
            button.target = self
            button.action = #selector(toggleWindow)
        }
        monitor.onRefresh = { [weak self] total in
            self?.item.button?.title = total > 0 ? " " + total.short : " —"
            self?.item.button?.toolTip = total > 0
                ? "TokenScope · \(total.formatted()) tokens measured today"
                : "TokenScope · No usage recorded today"
        }
        let host = NSHostingController(rootView: Dashboard(monitor: monitor))
        window = NSWindow(contentViewController: host)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.title = "TokenScope"
        window.isReleasedWhenClosed = false
        window.isMovableByWindowBackground = true
        window.delegate = self
        window.setContentSize(NSSize(width: 1020, height: 745))
        window.center()
        window.setFrameAutosaveName("TokenScopeWindow")
        let menu = NSMenu()
        let entry = menu.addItem(withTitle: "TokenScope", action: nil, keyEquivalent: "")
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Show TokenScope", action: #selector(show), keyEquivalent: "0").target = self
        appMenu.addItem(withTitle: "Refresh", action: #selector(refresh), keyEquivalent: "r").target = self
        appMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit TokenScope", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        entry.submenu = appMenu
        NSApp.mainMenu = menu
        show()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.refresh() }
        timer?.tolerance = 5
    }

    @objc func refresh() { monitor.refresh() }
    @objc func toggleWindow() {
        if window.isKeyWindow { window.performClose(nil) } else { show() }
    }
    @objc func show() {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
    func windowWillClose(_ notification: Notification) { NSApp.setActivationPolicy(.accessory) }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }
}
