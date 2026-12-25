import Foundation
import UsageCore

if CommandLine.arguments.contains("--report") {
    let start = Date()
    let index = UsageIndex()
    let snapshot = index.scan { i,n in
        if i % 50 == 0 { print("Indexing \(i)/\(n)") }
    }
    let summary = Summary(snapshot, period: .all)
    for info in snapshot.health {
        print("\(info.source.rawValue): \(info.status), \(info.files) files, \(info.records) readings, \(info.failed) incomplete")
    }
    print("All time: \(summary.total.total), today: \(Summary(snapshot,period: .today).total.total)")
    print("Scan duration: \(Date().timeIntervalSince(start)) s")
    exit(0)
}

import AppKit

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
