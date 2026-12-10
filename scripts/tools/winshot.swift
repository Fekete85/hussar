// Captures windows of one process: winshot <pid> <out-prefix> [title-substring]
// Writes <out-prefix>-<n>.png for every on-screen window (or only those whose title matches).
import CoreGraphics
import Foundation

let args = CommandLine.arguments
guard args.count >= 3, let pid = Int32(args[1]) else { print("usage: winshot <pid> <prefix> [title]"); exit(2) }
let filter = args.count > 3 ? args[3] : nil
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
var n = 0
for w in list where (w[kCGWindowOwnerPID as String] as? Int32) == pid && (w[kCGWindowLayer as String] as? Int) == 0 {
    let title = w[kCGWindowName as String] as? String ?? ""
    if let filter, !title.contains(filter) { continue }
    guard let id = w[kCGWindowNumber as String] as? Int else { continue }
    let out = "\(args[2])-\(n).png"
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    p.arguments = ["-x", "-o", "-l\(id)", out]
    try? p.run(); p.waitUntilExit()
    print("\(out)\t\(title)")
    n += 1
}
