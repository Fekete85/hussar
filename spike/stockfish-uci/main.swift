// Spike: drive Stockfish over UCI from Swift and print the evidence.
import Foundation

let path = CommandLine.arguments[1]
let p = Process()
p.executableURL = URL(fileURLWithPath: path)
let inPipe = Pipe(), outPipe = Pipe()
p.standardInput = inPipe; p.standardOutput = outPipe
try p.run()

var buffer = ""
func send(_ s: String) { inPipe.fileHandleForWriting.write((s + "\n").data(using: .utf8)!) }
func waitFor(_ prefix: String) -> [String] {
    var lines: [String] = []
    while true {
        if let r = buffer.range(of: "\n") {
            let line = String(buffer[..<r.lowerBound]); buffer.removeSubrange(..<r.upperBound)
            lines.append(line)
            if line.hasPrefix(prefix) { return lines }
            continue
        }
        let d = outPipe.fileHandleForReading.availableData
        if d.isEmpty { return lines }
        buffer += String(decoding: d, as: UTF8.self)
    }
}
let t0 = Date()
send("uci")
let id = waitFor("uciok").filter { $0.hasPrefix("id name") }
print("ENGINE:", id.first ?? "?")
send("setoption name Threads value 4"); send("setoption name Hash value 128"); send("isready")
_ = waitFor("readyok")
print(String(format: "handshake %.0f ms", Date().timeIntervalSince(t0) * 1000))
let positions = [
  ("startpos", "position startpos"),
  ("scholar-mate-threat", "position fen r1bqkbnr/pppp1ppp/2n5/4p2Q/2B1P3/8/PPPP1PPP/RNB1K1NR b KQkq - 3 3"),
  ("KQ-K", "position fen 8/8/8/4k3/8/8/8/3QK3 w - - 0 1"),
]
for (name, cmd) in positions {
    send(cmd); let t = Date(); send("go depth 18")
    let lines = waitFor("bestmove")
    let info = lines.last { $0.contains(" score ") && $0.contains(" pv ") } ?? ""
    let score = info.components(separatedBy: " score ").last?.components(separatedBy: " nodes").first ?? "?"
    print(String(format: "%@: %@ | score %@ | %.0f ms", name, lines.last!, score, Date().timeIntervalSince(t) * 1000))
}
send("quit"); p.waitUntilExit()
print("exit", p.terminationStatus)
