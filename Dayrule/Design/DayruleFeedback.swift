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

enum SoundPlaybackDecision: Equatable, Sendable {
    case play(FeedbackEvent.Sound, generation: UInt64)
    case fadeCompleteThenPlayAllClear(generation: UInt64)
    case suppress
}

/// Protects a still-playing finish after the 100 ms gate has already accepted.
struct SoundPlaybackCoordinator: Equatable, Sendable {
    static let completeFade: TimeInterval = 0.015

    var generation: UInt64 = 0
    var current: FeedbackEvent.Sound?
    var endsAt: TimeInterval = 0

    mutating func request(
        _ sound: FeedbackEvent.Sound,
        now: TimeInterval,
        duration: TimeInterval
    ) -> SoundPlaybackDecision {
        if current == .allClear, now < endsAt, sound == .complete {
            return .suppress
        }
        let fadeComplete = current == .complete && now < endsAt && sound == .allClear
        generation += 1
        current = sound
        endsAt = now + duration + (fadeComplete ? Self.completeFade : 0)
        if fadeComplete {
            return .fadeCompleteThenPlayAllClear(generation: generation)
        }
        return .play(sound, generation: generation)
    }

    func owns(_ generation: UInt64) -> Bool {
        generation == self.generation
    }

    func shouldReleaseSession(generation: UInt64, now: TimeInterval) -> Bool {
        owns(generation) && now >= endsAt
    }
}

enum ChecklistFeedback {
    static func shouldPulse(before: Bool?, after: Bool?) -> Bool {
        guard let before, let after else { return false }
        return before != after
    }
}
