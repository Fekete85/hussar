import SwiftUI
import AppKit
import AVFoundation
import ChessCore

/// The Higgsfield illustrations (see ASSETS.md).
@MainActor
public enum Art {
    private static var cache: [String: NSImage] = [:]
    public static func image(_ name: String) -> Image {
        if let i = cache[name] { return Image(nsImage: i) }
        let i = Bundle.module.url(forResource: name, withExtension: "png", subdirectory: "Art").flatMap(NSImage.init(contentsOf:))
            ?? Bundle.module.url(forResource: name, withExtension: "png").flatMap(NSImage.init(contentsOf:)) ?? NSImage()
        cache[name] = i
        return Image(nsImage: i)
    }
}

/// Short sound effects (Higgsfield, see ASSETS.md). Settings → "Sounds" turns them off.
/// Every piece has its own move sound; playback runs off the main thread (it cost 12–20 ms a move).
public enum Sounds {
    public enum Effect: String, CaseIterable, Sendable {
        case move, capture, check, castle, gameend, notify
        case pawn, knight, bishop, rook, queen, king
    }
    public static let enabledKey = "soundsEnabled"
    private static let queue = DispatchQueue(label: "hussar.sounds", qos: .userInitiated)
    nonisolated(unsafe) private static var players: [Effect: AVAudioPlayer] = [:]   // touched only on `queue`

    public static var enabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) == nil ? true : UserDefaults.standard.bool(forKey: enabledKey)
    }

    /// Loads every sound once, in the background (call at launch).
    public static func preload() { queue.async { for e in Effect.allCases { _ = player(e) } } }

    private static func player(_ e: Effect) -> AVAudioPlayer? {
        if let p = players[e] { return p }
        guard let url = Bundle.module.url(forResource: e.rawValue, withExtension: "m4a", subdirectory: "Sounds")
                ?? Bundle.module.url(forResource: e.rawValue, withExtension: "m4a"),
              let p = try? AVAudioPlayer(contentsOf: url) else { return nil }
        p.volume = 0.6
        p.prepareToPlay()
        players[e] = p
        return p
    }

    public static func play(_ e: Effect) {
        guard enabled else { return }
        queue.async {
            guard let p = player(e) ?? (e.isPiece ? player(.move) : nil) else { return }
            p.currentTime = 0
            p.play()
        }
    }

    /// The sound for a move: check > castle > capture > the moving piece's own sound.
    public static func play(for move: PlayedMove) {
        if move.givesCheck { play(.check) }
        else if move.rookFrom != nil { play(.castle) }
        else if move.captured != nil { play(.capture) }
        else { play(Effect(rawValue: move.piece.kind.rawValue) ?? .move) }
    }
}

extension Sounds.Effect {
    var isPiece: Bool { [.pawn, .knight, .bishop, .rook, .queen, .king].contains(self) }
}
