//
//  SessionFlow.swift
//  BalanceProject
//
//  Drives a guided session: AirPods check → Tests 1–5 → closing. Screens observe
//  `screen`, `airpodsStage` and `testStage`, and call the `press…` methods.
//
//  Each test records motion from the moment Start is pressed until it ends, and
//  logs the countdown, beep and Done times so analysis can cut the exact window.
//

import Foundation
import Observation
import SwiftData
import UIKit

@Observable
@MainActor
final class SessionFlow {

    enum Screen: Equatable {
        case intro
        case airpodsCheck
        case test(index: Int)
        case complete
    }

    enum Ear { case left, right }

    enum AirPodsCheckStage: Equatable {
        case playing(beepingEar: Ear?)
        case confirm
        case beginning
    }

    enum TestStage: Equatable {
        /// Instructions playing; Start is available.
        case instructions
        /// Start pressed (recording); participant getting into position.
        case preparing
        case countdown(Int)
        case measuring(beepAt: Date, endsAt: Date?, attempt: Int)
        /// "Done" wasn't pressed in time; instructions are repeating.
        case retrying(attempt: Int)
        /// Measurement over; waiting for Next.
        case finished
    }

    // MARK: Observed state

    private(set) var screen: Screen = .intro
    private(set) var airpodsStage: AirPodsCheckStage = .playing(beepingEar: nil)
    private(set) var testStage: TestStage = .instructions
    private(set) var session: BalanceSession?

    let tests = TestDefinition.all

    var currentTest: TestDefinition? {
        if case .test(let index) = screen { return tests[index] }
        return nil
    }

    // MARK: Dependencies

    private let audio = AudioGuide()
    private let recorder = MotionRecorder()
    private let relay = RelayClient()
    private let uploads: UploadQueue
    private var context: ModelContext?

    // MARK: Control

    private var flowTask: Task<Void, Never>?
    private var testTask: Task<Void, Error>?
    private var currentTrial: TrialSummary?

    private var startPressed = false
    private var donePressed = false
    private var nextPressed = false
    private var beepsConfirmed = false
    private var replayRequested = false
    private var endRequested = false

    init(uploads: UploadQueue) {
        self.uploads = uploads
    }

    // MARK: Participant actions

    func begin(participantId: String, context: ModelContext) {
        guard flowTask == nil else { return }
        self.context = context
        endRequested = false

        let session = BalanceSession(participantId: participantId)
        context.insert(session)
        save()
        self.session = session

        UIApplication.shared.isIdleTimerDisabled = true
        audio.activate()
        Task { await fetchSessionNumberHint(for: session) }

        flowTask = Task { await run() }
    }

    func confirmBeeps() { beepsConfirmed = true }
    func replayBeeps() { replayRequested = true }

    func pressStart() {
        guard testStage == .instructions else { return }
        startPressed = true
    }

    func pressDone() {
        guard case .measuring(_, .none, let attempt) = testStage, !donePressed else { return }
        log(.donePressed, at: Date(), attempt: attempt)
        donePressed = true
    }

    func pressNext() {
        guard testStage == .finished else { return }
        nextPressed = true
    }

    /// Skips the current test (keeps whatever was recorded) and moves to the next one.
    func skipCurrentTest() {
        testTask?.cancel()
    }

    /// Stops the whole session early. Recorded tests are kept and uploaded.
    func endSessionEarly() {
        endRequested = true
        testTask?.cancel()
        flowTask?.cancel()
    }

    /// Leaves the completion screen and returns to the introduction.
    func finish() {
        audio.deactivate()
        flowTask = nil
        session = nil
        screen = .intro
    }

    // MARK: Script

    private func run() async {
        do {
            try await runAirPodsCheck()
            for (index, test) in tests.enumerated() {
                screen = .test(index: index)
                try await runTestAllowingSkip(test)
            }
            completeSession(isComplete: true)
            try await audio.play(TestDefinition.closingClip)
        } catch {
            // Cancelled: the participant ended the session early.
            if screen != .complete { completeSession(isComplete: false) }
        }
    }

    private func runAirPodsCheck() async throws {
        screen = .airpodsCheck
        var clip = TestDefinition.airpodsCheckClip
        while true {
            // The ear beeps are part of the recording; its marks say when each one plays.
            airpodsStage = .playing(beepingEar: nil)
            try await audio.play(clip) { mark in
                switch mark {
                case "beep_right": self.airpodsStage = .playing(beepingEar: .right)
                case "beep_left": self.airpodsStage = .playing(beepingEar: .left)
                default: self.airpodsStage = .playing(beepingEar: nil)
                }
            }

            beepsConfirmed = false
            replayRequested = false
            airpodsStage = .confirm
            try await waitUntil { self.beepsConfirmed || self.replayRequested }
            if beepsConfirmed { break }
            clip = TestDefinition.airpodsCheckReplayClip
        }
        session?.headphones = AudioGuide.bluetoothOutputName
        airpodsStage = .beginning
        try await audio.play(TestDefinition.airpodsBeginClip)
    }

    /// Runs one test. A skip cancels only the test; ending the session propagates.
    private func runTestAllowingSkip(_ test: TestDefinition) async throws {
        let task = Task { try await runTest(test) }
        testTask = task
        do {
            try await withTaskCancellationHandler {
                try await task.value
            } onCancel: {
                task.cancel()
            }
        } catch {
            audio.stop()
            finishTrial(status: .skipped)
            if endRequested || Task.isCancelled { throw CancellationError() }
        }
        testTask = nil
    }

    private func runTest(_ test: TestDefinition) async throws {
        startPressed = false
        donePressed = false
        nextPressed = false
        currentTrial = TrialSummary(testId: test.id, number: test.number, name: test.name, status: .completed)
        testStage = .instructions

        // Instructions play until Start; pressing Start early cuts them off.
        let narration = Task { try await audio.play(test.preStartClips) }
        defer { narration.cancel() }
        try await waitUntil { self.startPressed }
        narration.cancel()
        audio.stop()

        recorder.start()
        currentTrial?.startDate = Date()
        log(.startPressed, at: Date(), attempt: 1)
        testStage = .preparing
        try await Task.sleep(for: .seconds(TestDefinition.pauseAfterStart))

        var attempt = 1
        var clips = test.postStartClips
        measuring: while true {
            try await audio.play(clips)
            let beepAt = try await countdown(attempt: attempt)
            log(.startBeep, at: beepAt, attempt: attempt)

            switch test.measurement {
            case .fixed(let seconds):
                let endsAt = beepAt.addingTimeInterval(seconds)
                testStage = .measuring(beepAt: beepAt, endsAt: endsAt, attempt: attempt)
                try await Task.sleep(for: .seconds(max(0, endsAt.timeIntervalSinceNow)))
                let endBeep = try await audio.play(TestDefinition.endBeepClip)
                log(.endBeep, at: endBeep.time(of: "beep") ?? endBeep.heardAt, attempt: attempt)
                break measuring

            case .untilDone(let timeout, let retryClips):
                donePressed = false
                testStage = .measuring(beepAt: beepAt, endsAt: nil, attempt: attempt)
                let pressed = try await waitUntil(deadline: beepAt.addingTimeInterval(timeout)) { self.donePressed }
                if pressed { break measuring }

                log(.timeout, at: Date(), attempt: attempt)
                if attempt >= AppConfig.maxDoneAttempts {
                    currentTrial?.status = .timedOut
                    break measuring
                }
                attempt += 1
                currentTrial?.attempts = attempt
                testStage = .retrying(attempt: attempt)
                clips = retryClips
            }
        }

        // Still set only if Done ended the last attempt.
        let endedWithDone = donePressed
        finishTrial(status: currentTrial?.status ?? .completed)
        testStage = .finished
        if endedWithDone {
            try await audio.play(TestDefinition.doneAcknowledgementClip)
        }
        try await audio.play(test.endClips)
        if test.waitsForNext {
            try await waitUntil { self.nextPressed }
        }
    }

    /// Plays "3, 2, 1" and the start beep, and returns when the beep reached the ear.
    private func countdown(attempt: Int) async throws -> Date {
        log(.countdownStart, at: Date(), attempt: attempt)
        testStage = .countdown(3)
        let playback = try await audio.play(TestDefinition.countdownClip) { mark in
            if let number = Int(mark) { self.testStage = .countdown(number) }
        }
        return playback.time(of: "beep") ?? Date()
    }

    // MARK: Recording

    private func log(_ kind: TrialEvent.Kind, at time: Date, attempt: Int) {
        currentTrial?.events.append(TrialEvent(kind: kind, time: time, attempt: attempt))
    }

    /// Stops recording, writes the CSV and stores the trial on the session.
    private func finishTrial(status: TrialStatus) {
        guard var trial = currentTrial, let session else { return }
        currentTrial = nil

        let data = recorder.stop()
        trial.status = status
        trial.endDate = Date()
        if status == .skipped {
            trial.events.append(TrialEvent(kind: .skipped, time: Date(), attempt: trial.attempts))
        }
        trial.airpodsSamples = data.airpods.count
        trial.phoneSamples = data.phone.count

        if !data.airpods.isEmpty || !data.phone.isEmpty {
            let fileName = "\(trial.testId).csv"
            do {
                try MotionCSV.write(airpods: data.airpods, phone: data.phone,
                                    to: session.directory.appendingPathComponent(fileName))
                trial.csvFileName = fileName
            } catch {
                print("Failed to write \(fileName): \(error)")
            }
        }

        session.upsert(trial)
        save()
    }

    private func completeSession(isComplete: Bool) {
        guard let session else { return }
        session.endDate = Date()
        session.isComplete = isComplete
        // Tests never reached are recorded as skipped so REDCap shows the full picture.
        for test in tests where !session.trials.contains(where: { $0.testId == test.id }) {
            session.upsert(TrialSummary(testId: test.id, number: test.number, name: test.name, status: .skipped, attempts: 0))
        }
        session.trials.sort { $0.number < $1.number }
        save()
        UIApplication.shared.isIdleTimerDisabled = false
        screen = .complete
        if let context { uploads.flush(context: context) }
    }

    // MARK: Helpers

    /// Polls `condition` every 50 ms. Returns false if `deadline` passes first.
    @discardableResult
    private func waitUntil(deadline: Date? = nil, _ condition: () -> Bool) async throws -> Bool {
        while !condition() {
            if let deadline, Date() >= deadline { return false }
            try await Task.sleep(for: .milliseconds(50))
        }
        return true
    }

    private func save() {
        do { try context?.save() } catch { print("Failed to save session: \(error)") }
    }

    private func fetchSessionNumberHint(for session: BalanceSession) async {
        guard let status = try? await relay.participant(session.participantId) else { return }
        if session.sessionNumber == nil { session.sessionNumber = status.nextSessionNumber }
    }
}
