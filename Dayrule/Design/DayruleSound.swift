import Foundation
#if canImport(AVFoundation)
import AVFoundation
#endif

/// Soft ambient feedback cues (complete, add, trash, undo, sync, all-clear).
///
/// Ambient on iOS so the silent switch is respected. Fail-open if the asset
/// or session is unavailable — work must never depend on audio. Mac uses the
/// same CAF playback (no separate NSSound path).
@MainActor
enum DayruleSound {
    enum Kind: String {
        case complete = "complete-chime"
        case add = "feedback-add"
        case trash = "feedback-trash"
        case undo = "feedback-undo"
        case syncOk = "feedback-sync-ok"
        case syncFail = "feedback-sync-fail"
        case allClear = "feedback-all-clear"
    }

    private static let resourceExt = "caf"

    /// When set, the next `playComplete()` uses this kind (list emptied).
    private static var pendingComplete: Kind = .complete

    #if canImport(AVFoundation)
    /// Retained until playback finishes (otherwise ARC stops the cue mid-note).
    private static var player: AVAudioPlayer?
    #endif

    /// Prefer the all-clear cue for the next checkbox complete transition.
    static func armAllClear() {
        pendingComplete = .allClear
    }

    static func playComplete() {
        let kind = pendingComplete
        pendingComplete = .complete
        play(kind)
    }

    static func play(_ kind: Kind) {
        guard DeviceFeedbackPrefs.soundsEnabled else { return }

        #if os(iOS)
        // Soft feedback only when the ringer is on; never duck other audio.
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true, options: [])
        #endif

        #if canImport(AVFoundation)
        guard let url = Bundle.main.url(forResource: kind.rawValue, withExtension: resourceExt) else {
            return
        }
        do {
            let next = try AVAudioPlayer(contentsOf: url)
            next.volume = volume(for: kind)
            next.prepareToPlay()
            player = next
            next.play()
        } catch {
            // Fail open — haptics / UI still proceed.
        }
        #endif
    }

    private static func volume(for kind: Kind) -> Float {
        switch kind {
        case .complete: 0.55
        case .allClear: 0.48
        case .add: 0.38
        case .trash: 0.34
        case .undo: 0.36
        case .syncOk: 0.28
        case .syncFail: 0.32
        }
    }
}
