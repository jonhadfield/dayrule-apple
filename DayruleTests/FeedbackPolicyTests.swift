import Foundation
import Testing
@testable import Dayrule

@Suite("Feedback policy")
@MainActor
struct FeedbackPolicyTests {
    private func makeModel() -> (AppModel, RecordingFeedbackSink) {
        let model = AppModel()
        let sink = RecordingFeedbackSink()
        model.feedbackSink = sink
        model.testingSetPhase(.unlocked)
        return (model, sink)
    }

    private func todayString() -> LocalDate {
        When.toLocalDate(Date())
    }

    @Test("completing one open to-do plays Complete and a light impact")
    func completeOne() {
        let (model, sink) = makeModel()
        let world = World()
        let todo = world.todo(title: "Write", start: .ready, startDate: todayString())
        world.todo(title: "Still open", start: .ready, startDate: todayString())
        model.store.hydrate(world.e)

        let openBefore = model.openWorkCount(in: .today)
        #expect(openBefore == 2)
        model.store.run("Complete") { d, env in
            Commands.setStatus(d, env, ids: [todo.id], status: .completed)
        }
        #expect(model.openWorkCount(in: .today) == 1)
        model.feedbackCompleted(list: .today, openBefore: openBefore)

        #expect(sink.events == [
            FeedbackEvent(source: "complete", sound: .complete, haptic: .light),
        ])
    }

    @Test("clearing the last open Today item plays All clear")
    func allClearToday() {
        let (model, sink) = makeModel()
        let world = World()
        world.e.settings.moveToDone = .daily
        let todo = world.todo(title: "Last", start: .ready, startDate: todayString())
        model.store.hydrate(world.e)

        let openBefore = model.openWorkCount(in: .today)
        #expect(openBefore == 1)
        model.store.run("Complete") { d, env in
            Commands.setStatus(d, env, ids: [todo.id], status: .completed)
        }
        #expect(model.openWorkCount(in: .today) == 0)
        model.feedbackCompleted(list: .today, openBefore: openBefore)

        #expect(sink.events == [
            FeedbackEvent(source: "complete", sound: .allClear, haptic: .success),
        ])
    }

    @Test("Today All clear counts an open project")
    func allClearIncludesProject() {
        let (model, sink) = makeModel()
        let world = World()
        let project = world.project(title: "Kitchen", start: .ready, startDate: todayString())
        model.store.hydrate(world.e)

        let openBefore = model.openWorkCount(in: .today)
        #expect(openBefore == 1)
        model.store.run("Complete") { d, env in
            Commands.setStatus(d, env, ids: [project.id], status: .completed)
        }
        model.feedbackCompleted(list: .today, openBefore: openBefore, source: "completeProject")

        #expect(sink.events.last?.sound == .allClear)
    }

    @Test("completing a selection emits one cue")
    func completeSelectionOnce() {
        let (model, sink) = makeModel()
        let world = World()
        let a = world.todo(title: "A")
        let b = world.todo(title: "B")
        model.store.hydrate(world.e)

        let openBefore = model.openWorkCount(in: .inbox)
        model.store.run("Complete") { d, env in
            Commands.setStatus(d, env, ids: [a.id, b.id], status: .completed)
        }
        model.feedbackCompleted(list: .inbox, openBefore: openBefore, source: "completeSelection")

        #expect(sink.events.count == 1)
        #expect(sink.events[0].sound == .allClear)
        #expect(sink.events[0].source == "completeSelection")
    }

    @Test("reopen is a selection tick with no sound")
    func reopenSilent() {
        let (model, sink) = makeModel()
        model.feedbackReopen()
        #expect(sink.events == [
            FeedbackEvent(source: "reopen", sound: nil, haptic: .selection),
        ])
    }

    @Test("Add is a light impact with no sound")
    func addHapticOnly() {
        let (model, sink) = makeModel()
        model.feedbackAdd()
        #expect(sink.events == [
            FeedbackEvent(source: "add", sound: nil, haptic: .light),
        ])
    }

    @Test("Trash is a medium impact with no sound")
    func trashHapticOnly() {
        let (model, sink) = makeModel()
        model.feedbackTrash()
        #expect(sink.events == [
            FeedbackEvent(source: "trash", sound: nil, haptic: .medium),
        ])
    }

    @Test("Undo does not replay Complete")
    func undoDoesNotReplayComplete() {
        let (model, sink) = makeModel()
        let world = World()
        let todo = world.todo(title: "Undo me")
        model.store.hydrate(world.e)
        let openBefore = model.openWorkCount(in: .inbox)
        model.store.run("Complete") { d, env in
            Commands.setStatus(d, env, ids: [todo.id], status: .completed)
        }
        model.feedbackCompleted(list: .inbox, openBefore: openBefore)
        sink.reset()

        model.undoLast()
        #expect(sink.events == [
            FeedbackEvent(source: "undo", sound: nil, haptic: .light),
        ])
        #expect(model.entities.todos[todo.id]?.status == .open)
    }

    @Test("a remote completion does not emit feedback")
    func remoteChangeSilent() {
        let (model, sink) = makeModel()
        let world = World()
        let todo = world.todo(title: "Remote")
        model.store.hydrate(world.e)
        model.store.run("Complete") { d, env in
            Commands.setStatus(d, env, ids: [todo.id], status: .completed)
        }
        #expect(sink.events.isEmpty)
    }

    @Test("trashing the last Today item stays quiet")
    func trashLastTodaySilent() {
        let (model, sink) = makeModel()
        let world = World()
        let todo = world.todo(title: "Last", start: .ready, startDate: todayString())
        model.store.hydrate(world.e)
        #expect(model.openWorkCount(in: .today) == 1)

        model.store.run("Trash") { d, env in
            Commands.trashItems(d, env, ids: [todo.id])
        }
        model.feedbackTrash()

        #expect(model.openWorkCount(in: .today) == 0)
        #expect(sink.events == [
            FeedbackEvent(source: "trash", sound: nil, haptic: .medium),
        ])
    }

    @Test("undo with nothing to undo stays quiet")
    func undoNoOpSilent() {
        let (model, sink) = makeModel()
        model.undoLast()
        model.redoLast()
        #expect(sink.events.isEmpty)
    }

    @Test("clearing the last open Inbox item plays All clear")
    func allClearInbox() {
        let (model, sink) = makeModel()
        let world = World()
        let todo = world.todo(title: "Last inbox")
        model.store.hydrate(world.e)

        let openBefore = model.openWorkCount(in: .inbox)
        #expect(openBefore == 1)
        model.store.run("Complete") { d, env in
            Commands.setStatus(d, env, ids: [todo.id], status: .completed)
        }
        model.feedbackCompleted(list: .inbox, openBefore: openBefore)

        #expect(sink.events == [
            FeedbackEvent(source: "complete", sound: .allClear, haptic: .success),
        ])
    }

    @Test("reopening then completing the last item plays All clear once")
    func reopenThenCompleteLast() {
        let (model, sink) = makeModel()
        let world = World()
        let todo = world.todo(title: "Again", start: .ready, startDate: todayString())
        model.store.hydrate(world.e)

        var openBefore = model.openWorkCount(in: .today)
        model.store.run("Complete") { d, env in
            Commands.setStatus(d, env, ids: [todo.id], status: .completed)
        }
        model.feedbackCompleted(list: .today, openBefore: openBefore)
        #expect(sink.events.last?.sound == .allClear)

        model.store.run("Reopen") { d, env in
            Commands.setStatus(d, env, ids: [todo.id], status: .open)
        }
        model.feedbackReopen()

        openBefore = model.openWorkCount(in: .today)
        model.store.run("Complete") { d, env in
            Commands.setStatus(d, env, ids: [todo.id], status: .completed)
        }
        model.feedbackCompleted(list: .today, openBefore: openBefore)

        #expect(sink.events.map(\.sound) == [.allClear, nil, .allClear])
        #expect(sink.events.map(\.haptic) == [.success, .selection, .success])
    }

    @Test("two windows share one command decision")
    func sharedModelEmitsOnce() {
        let (model, sink) = makeModel()
        model.feedbackCompleted(list: .inbox, openBefore: 2)
        #expect(sink.events.count == 1)
    }

    @Test("the same unresolved error pulses once")
    func errorRepeatSuppressed() {
        let (model, sink) = makeModel()
        model.feedbackFailed("Couldn’t understand that date.", source: "when")
        model.feedbackFailed("Couldn’t understand that date.", source: "when")
        #expect(sink.events.count == 1)
        model.feedbackAdd()
        model.feedbackFailed("Couldn’t understand that date.", source: "when")
        #expect(sink.events.count == 3)
    }

    @Test("a different field pulses even when the message matches")
    func errorSourceIsIndependent() {
        let (model, sink) = makeModel()
        model.feedbackFailed("Couldn’t understand that date.", source: "when")
        model.feedbackFailed("Couldn’t understand that date.", source: "deadline")
        #expect(sink.events.map(\.source) == ["when", "deadline"])
        model.resolveValidationError(source: "deadline")
        model.feedbackFailed("Couldn’t understand that date.", source: "deadline")
        #expect(sink.events.count == 3)
    }

    @Test("editing a field lets the same source pulse again")
    func resolvedAttemptPulsesAgain() {
        let (model, sink) = makeModel()
        model.feedbackFailed("Couldn’t understand that date.", source: "when")
        model.resolveValidationError(source: "when")
        model.feedbackFailed("Couldn’t understand that date.", source: "when")
        #expect(sink.events.count == 2)
    }

    @Test("a successful sync lets the same later failure pulse again")
    func successfulSyncClearsRememberedError() {
        let (model, sink) = makeModel()
        model.syncStatus = .offline("")
        model.testingReportExplicitSyncOutcome()
        #expect(sink.events.count == 1)
        model.syncStatus = .synced
        model.testingReportExplicitSyncOutcome()
        model.syncStatus = .offline("")
        model.testingReportExplicitSyncOutcome()
        #expect(sink.events.count == 2)
        model.testingReportExplicitSyncOutcome()
        #expect(sink.events.count == 2)
    }

    @Test("automatic error notices do not pulse")
    func automaticNoticeSilent() {
        let (model, sink) = makeModel()
        model.notices.post(Notice(kind: .error, message: "Sync wrote nothing."))
        #expect(sink.events.isEmpty)
    }

    @Test("All clear gain is quieter than the old mix")
    func allClearGain() {
        #expect(DayruleSound.volume(for: .allClear) == 0.25)
        #expect(DayruleSound.volume(for: .complete) == 0.55)
    }

    @Test("ordinary completion sounds coalesce inside 100 ms")
    func coalesceComplete() {
        var gate = SoundPlaybackGate()
        let start = ContinuousClock.now
        let first = gate.accept(.complete, now: start)
        let burst = gate.accept(.complete, now: start + .milliseconds(40))
        let milestone = gate.accept(.allClear, now: start + .milliseconds(50))
        let afterMilestone = gate.accept(.complete, now: start + .milliseconds(80))
        let later = gate.accept(.complete, now: start + .milliseconds(200))
        #expect(first)
        #expect(!burst)
        #expect(milestone)
        #expect(!afterMilestone)
        #expect(later)
    }

    @Test("All clear fades a still-playing Complete")
    func allClearFadesComplete() {
        var coordinator = SoundPlaybackCoordinator()
        let first = coordinator.request(.complete, now: 0, duration: 0.33)
        let finish = coordinator.request(.allClear, now: 0.08, duration: 0.45)
        #expect(first == .play(.complete, generation: 1))
        #expect(finish == .fadeCompleteThenPlayAllClear(generation: 2))
        #expect(!coordinator.shouldReleaseSession(generation: 1, now: 0.40))
        #expect(coordinator.shouldReleaseSession(generation: 2, now: 0.55))
    }

    @Test("ordinary audio stays quiet while All clear is audible")
    func finishSuppressesOrdinaryCue() {
        var coordinator = SoundPlaybackCoordinator()
        _ = coordinator.request(.allClear, now: 0, duration: 0.45)
        let ordinary = coordinator.request(.complete, now: 0.12, duration: 0.33)
        let later = coordinator.request(.complete, now: 0.50, duration: 0.33)
        #expect(ordinary == .suppress)
        #expect(later == .play(.complete, generation: 2))
    }

    @Test("an old playback callback cannot release a newer session")
    func staleGenerationDoesNotRelease() {
        var coordinator = SoundPlaybackCoordinator()
        _ = coordinator.request(.complete, now: 0, duration: 0.33)
        _ = coordinator.request(.allClear, now: 0.08, duration: 0.45)
        #expect(!coordinator.owns(1))
        #expect(coordinator.owns(2))
        #expect(!coordinator.shouldReleaseSession(generation: 1, now: 1))
    }

    @Test("a missing checklist row emits no tick")
    func missingChecklistRowIsSilent() {
        #expect(!ChecklistFeedback.shouldPulse(before: nil, after: nil))
        #expect(!ChecklistFeedback.shouldPulse(before: true, after: true))
        #expect(ChecklistFeedback.shouldPulse(before: false, after: true))
    }

    @Test("open Today count ignores completed rows kept by Done mode")
    func openCountIgnoresCompleted() {
        let world = World()
        world.e.settings.moveToDone = .manually
        let open = world.todo(title: "Open", start: .ready, startDate: todayString())
        world.todo(
            title: "Done",
            status: .completed,
            start: .ready,
            startDate: todayString(),
            completedAt: "2026-12-30T09:00:00.000Z"
        )
        let ctx = Lists.Context(today: todayString(), keepVisible: nil)
        #expect(Lists.today(world.e, ctx).contains(where: { $0.id == open.id }))
        #expect(Lists.openTodayCount(world.e, ctx) == 1)
    }
}
