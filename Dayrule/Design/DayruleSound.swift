import Foundation
#if canImport(AVFoundation)
import AVFoundation
#endif

/// Soft ambient feedback cues. The current policy plays Complete and All clear only.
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
    private static var gate = SoundPlaybackGate()
    private static var coordinator = SoundPlaybackCoordinator()

    #if canImport(AVFoundation)
    /// Lazily prepared and reused so a tap does not rebuild the player.
    private static var completePlayer: AVAudioPlayer?
    private static var allClearPlayer: AVAudioPlayer?
    private static var sessionRelease: Task<Void, Never>?
    private static var fadeTask: Task<Void, Never>?
    #endif

    static func play(_ kind: Kind) {
        guard DeviceFeedbackPrefs.soundsEnabled else { return }
        guard kind == .complete || kind == .allClear else { return }

        let sound: FeedbackEvent.Sound = kind == .allClear ? .allClear : .complete
        guard gate.accept(sound, now: .now) else { return }

        #if canImport(AVFoundation)
        let duration = preparedPlayer(for: kind)?.duration ?? 0.35
        let decision = coordinator.request(
            sound,
            now: ProcessInfo.processInfo.systemUptime,
            duration: duration
        )
        switch decision {
        case .suppress:
            return
        case .play(_, let generation):
            startPlayback(kind, generation: generation)
        case .fadeCompleteThenPlayAllClear(let generation):
            fadeCompleteThenPlayAllClear(generation: generation)
        }
        #endif
    }

    static func volume(for kind: Kind) -> Float {
        switch kind {
        case .complete: 0.55
        case .allClear: 0.25
        case .add: 0.38
        case .trash: 0.34
        case .undo: 0.36
        case .syncOk: 0.28
        case .syncFail: 0.32
        }
    }

    #if canImport(AVFoundation)
    private static func startPlayback(_ kind: Kind, generation: UInt64) {
        guard coordinator.owns(generation) else { return }
        guard activateSession() else { return }
        guard let player = preparedPlayer(for: kind) else {
            deactivateSession(generation: generation)
            return
        }
        if player.isPlaying {
            player.stop()
            player.currentTime = 0
        }
        player.volume = volume(for: kind)
        guard player.play() else {
            deactivateSession(generation: generation)
            return
        }
        scheduleSessionRelease(after: player.duration, generation: generation)
    }

    private static func fadeCompleteThenPlayAllClear(generation: UInt64) {
        fadeTask?.cancel()
        if let completePlayer, completePlayer.isPlaying {
            completePlayer.setVolume(0, fadeDuration: SoundPlaybackCoordinator.completeFade)
        }
        fadeTask = Task { @MainActor in
            let nanos = UInt64(SoundPlaybackCoordinator.completeFade * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanos)
            guard !Task.isCancelled, coordinator.owns(generation) else { return }
            if let completePlayer {
                completePlayer.stop()
                completePlayer.currentTime = 0
                completePlayer.volume = volume(for: .complete)
            }
            startPlayback(.allClear, generation: generation)
        }
    }

    private static func activateSession() -> Bool {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try session.setActive(true, options: [])
            return true
        } catch {
            return false
        }
        #else
        return true
        #endif
    }

    private static func deactivateSession(generation: UInt64) {
        #if os(iOS)
        guard coordinator.shouldReleaseSession(
            generation: generation,
            now: ProcessInfo.processInfo.systemUptime
        ) else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        #endif
    }

    private static func preparedPlayer(for kind: Kind) -> AVAudioPlayer? {
        switch kind {
        case .complete:
            if completePlayer == nil { completePlayer = makePlayer(kind) }
            return completePlayer
        case .allClear:
            if allClearPlayer == nil { allClearPlayer = makePlayer(kind) }
            return allClearPlayer
        default:
            return nil
        }
    }

    private static func makePlayer(_ kind: Kind) -> AVAudioPlayer? {
        guard let url = Bundle.main.url(forResource: kind.rawValue, withExtension: resourceExt) else {
            return nil
        }
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.volume = volume(for: kind)
            player.prepareToPlay()
            return player
        } catch {
            return nil
        }
    }

    private static func scheduleSessionRelease(after duration: TimeInterval, generation: UInt64) {
        #if os(iOS)
        sessionRelease?.cancel()
        sessionRelease = Task { @MainActor in
            let nanos = UInt64(max(duration, 0.05) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanos)
            guard !Task.isCancelled else { return }
            deactivateSession(generation: generation)
        }
        #endif
    }
    #endif
}
