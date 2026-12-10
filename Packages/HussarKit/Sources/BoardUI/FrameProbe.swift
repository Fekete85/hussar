import SwiftUI
import AppKit
import QuartzCore

/// Frame-time measurement for the performance check (D11), on only with `-frameStats`.
/// A display link records every frame interval; a hitch is a frame longer than 1.5× the display's.
@MainActor
public final class FrameStats {
    public static let shared = FrameStats()
    public static let enabled = ProcessInfo.processInfo.arguments.contains("-frameStats")
    private(set) var intervals: [Double] = []
    private(set) var expected: Double = 1.0 / 120
    private var last: CFTimeInterval?

    private var frozen = false
    /// Stops recording (the demo finished), so later idle frames do not dilute the result.
    public func freeze() { frozen = true }

    func tick(_ link: CADisplayLink) {
        guard !frozen else { return }
        if let l = last { intervals.append(link.timestamp - l) }
        last = link.timestamp
        expected = max(link.duration, 1.0 / 240)
        if intervals.count > 4000 { intervals.removeFirst(1000) }
    }

    public func reset() { intervals = []; last = nil; frozen = false }

    public var summary: String {
        guard !intervals.isEmpty else { return "frames=0" }
        let s = intervals.sorted()
        let p99 = s[min(s.count - 1, Int(Double(s.count) * 0.99))]
        let hitches = s.filter { $0 > expected * 1.5 }.count
        return String(format: "frames=%d hz=%.0f median=%.2fms p99=%.2fms max=%.2fms hitches=%d (%.1f%%)",
                      s.count, 1 / expected, s[s.count / 2] * 1000, p99 * 1000, s.last! * 1000, hitches, 100 * Double(hitches) / Double(s.count))
    }
}

struct FrameProbe: NSViewRepresentable {
    func makeNSView(context: Context) -> ProbeView { ProbeView() }
    func updateNSView(_ v: ProbeView, context: Context) {}

    final class ProbeView: NSView {
        private var link: CADisplayLink?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            link?.invalidate()
            guard window != nil else { return }
            let l = displayLink(target: self, selector: #selector(tick(_:)))
            l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            l.add(to: .main, forMode: .common)
            link = l
        }
        @objc func tick(_ l: CADisplayLink) { MainActor.assumeIsolated { FrameStats.shared.tick(l) } }
    }
}

/// Reduce Motion: the system setting, or `-reduceMotion` (for testing both paths).
public enum Motion {
    public static let forced = ProcessInfo.processInfo.arguments.contains("-reduceMotion")
    /// The move animation for the current setting.
    public static func move(reduce: Bool) -> Animation {
        reduce ? .easeInOut(duration: 0.12) : .spring(duration: 0.26, bounce: 0.12)
    }
}
