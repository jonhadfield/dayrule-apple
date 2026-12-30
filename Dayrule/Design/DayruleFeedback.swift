import Foundation

/// One deliberate action: at most one sound and one haptic.
struct FeedbackEvent: Equatable, Sendable {
    enum Sound: String, Equatable, Sendable {
        case complete
        case allClear
    }

    enum Haptic: String, Equatable, Sendable {
        case light
        case medium
        case selection
        case success
        case error
    }

    var source: String
    var sound: Sound?
    var haptic: Haptic?
}

/// Test seam: production plays through `LiveFeedbackSink`; tests record events.
@MainActor
protocol FeedbackSink: AnyObject {
    func emit(_ event: FeedbackEvent)
}

@MainActor
final class RecordingFeedbackSink: FeedbackSink {
    private(set) var events: [FeedbackEvent] = []

    func emit(_ event: FeedbackEvent) {
        events.append(event)
    }

    func reset() {
        events.removeAll()
    }
}

/// Plays the two in-app sounds and asks the model to pulse the matching haptic.
@MainActor
final class LiveFeedbackSink: FeedbackSink {
    weak var model: AppModel?

    func emit(_ event: FeedbackEvent) {
        if let sound = event.sound {
            switch sound {
            case .complete:
                DayruleSound.play(.complete)
            case .allClear:
                DayruleSound.play(.allClear)
            }
        }
        if let haptic = event.haptic {
            model?.pulseHaptic(haptic, source: event.source)
        }
    }
}

/// 100 ms coalesce for ordinary completion sounds. All clear wins; nothing queues.
struct SoundPlaybackGate: Equatable, Sendable {
    var lastPlayedAt: ContinuousClock.Instant?
    var lastSound: FeedbackEvent.Sound?

    static let minimumGap: Duration = .milliseconds(100)

    mutating func accept(_ sound: FeedbackEvent.Sound, now: ContinuousClock.Instant) -> Bool {
        if let previous = lastPlayedAt, now - previous < Self.minimumGap {
            if sound == .allClear, lastSound != .allClear {
                lastPlayedAt = now
                lastSound = sound
                return true
            }
            return false
        }
        lastPlayedAt = now
        lastSound = sound
        return true
    }
}
