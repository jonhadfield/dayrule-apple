import Foundation
#if canImport(AVFoundation)
import AVFoundation
#endif

/// Soft ascending chime when a to-do is marked complete.
///
/// Ambient on iOS so the silent switch is respected. Fail-open if the asset
/// or session is unavailable — completion must never depend on audio.
@MainActor
enum CompleteChime {
    private static let resourceName = "complete-chime"
    private static let resourceExt = "caf"

    #if canImport(AVFoundation)
    /// Retained until playback finishes (otherwise ARC stops the chime mid-note).
    private static var player: AVAudioPlayer?
    #endif

    static func play() {
        #if os(iOS)
        // Soft feedback only when the ringer is on; never duck other audio.
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true, options: [])
        #endif

        #if canImport(AVFoundation)
        guard let url = Bundle.main.url(forResource: resourceName, withExtension: resourceExt) else {
            return
        }
        do {
            let next = try AVAudioPlayer(contentsOf: url)
            next.volume = 0.55
            next.prepareToPlay()
            player = next
            next.play()
        } catch {
            // Fail open — haptic still fires from the checkbox.
        }
        #endif
    }
}
