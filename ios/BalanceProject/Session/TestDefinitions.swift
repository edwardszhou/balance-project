//
//  TestDefinitions.swift
//  BalanceProject
//
//  The guided session, as data. Clip ids refer to Resources/Voice2/voice_clips.json.
//  Each test runs:
//
//    preStartClips → [wait for Start] → (recording begins) → postStartClips
//      → 3, 2, 1 + start beep → measurement → endClips → [wait for Next]
//
//  When a test ends with Done, "thank you" plays before its endClips.
//

import Foundation

struct TestDefinition: Identifiable {
    enum Measurement {
        /// Ends automatically with an end beep (Tests 1–3).
        case fixed(seconds: Double)
        /// Ends when the participant presses Done. If they don't within `timeout`,
        /// `retryClips` play and the countdown restarts (Tests 4–5).
        case untilDone(timeout: Double, retryClips: [String])
    }

    let id: String            // REDCap field prefix: t1 … t5
    let number: Int
    let name: String

    /// Spoken when the test screen appears; ends by asking the participant to press Start.
    let preStartClips: [String]
    /// Spoken after Start, while the participant gets into position.
    let postStartClips: [String]
    let measurement: Measurement
    /// Spoken after the measurement ends.
    let endClips: [String]
    /// Tests 1–4 wait for "Next"; Test 5 goes straight to the closing.
    let waitsForNext: Bool

    /// On-screen text before Start is pressed.
    let placementText: String
    /// On-screen text once the participant is getting into position.
    let positionText: String
    let safetyText: String?
}

extension TestDefinition {
    /// Welcome, the right and left ear beeps, and what to do if one wasn't heard.
    static let airpodsCheckClip = "airpods_check"
    /// The same without "Welcome to Balance Track", for "Play the beeps again".
    static let airpodsCheckReplayClip = "airpods_check_replay"
    static let airpodsBeginClip = "airpods_begin"
    static let closingClip = "closing"
    /// "3, 2, 1" then the start beep; its marks "3", "2", "1" and "beep" drive the screen and the log.
    static let countdownClip = "countdown"
    /// Its "beep" mark is the logged end beep.
    static let endBeepClip = "end_beep"
    /// Played when the participant presses Done.
    static let doneAcknowledgementClip = "thank_you"

    /// Pause after Start before the next instructions, so the participant can step back.
    static let pauseAfterStart: Double = 2

    static let all: [TestDefinition] = [
        TestDefinition(
            id: "t1", number: 1, name: "Standing Balance: Eyes Open",
            preStartClips: ["t1_before_start"],
            postStartClips: ["t1_after_start"],
            measurement: .fixed(seconds: 30),
            endClips: ["test_done"],
            waitsForNext: true,
            placementText: "Place your phone on a nearby stable surface, press Start, then step back and wait for instructions.",
            positionText: "Stand with your feet together, hands by your side, and eyes open. Look straight ahead.",
            safetyText: "If you feel unsafe at any time, step toward the nearby surface."
        ),
        TestDefinition(
            id: "t2", number: 2, name: "Standing Balance: Eyes Closed",
            preStartClips: ["t2_before_start"],
            postStartClips: ["t2_after_start"],
            measurement: .fixed(seconds: 30),
            endClips: ["test_done"],
            waitsForNext: true,
            placementText: "Place your phone on a nearby stable surface, press Start, then step back and wait for instructions.",
            positionText: "Stand with your feet together, hands by your side. Look straight ahead, then close your eyes.",
            safetyText: "If you feel unsafe at any time, open your eyes and step toward the nearby surface."
        ),
        TestDefinition(
            id: "t3", number: 3, name: "Tandem Stance: Eyes Open",
            preStartClips: ["t3_before_start"],
            postStartClips: ["t3_after_start"],
            measurement: .fixed(seconds: 30),
            endClips: ["test_done"],
            waitsForNext: true,
            placementText: "Place your phone on a nearby stable surface, press Start, then step back.",
            positionText: "Dominant foot (the one you kick a ball with) in back, other foot directly in front. Hands by your side, eyes open.",
            safetyText: "If you feel unsteady at any time, step out of position or grab the nearby support."
        ),
        TestDefinition(
            id: "t4", number: 4, name: "Five Times Sit-to-Stand",
            preStartClips: ["t4_before_start"],
            postStartClips: ["t4_after_start"],
            measurement: .untilDone(timeout: 30, retryClips: ["retry_no_done", "t4_after_start"]),
            endClips: ["test_done"],
            waitsForNext: true,
            placementText: "Sit on a sturdy chair. Place your phone on a stable surface within arm's reach, then press Start.",
            positionText: "Arms crossed over your chest, palms flat on each shoulder. After the beep, stand up and sit down 5 times as quickly as you can, then press Done.",
            safetyText: nil
        ),
        TestDefinition(
            id: "t5", number: 5, name: "Modified Timed Up and Go",
            preStartClips: ["t5_before_start"],
            postStartClips: ["t5_after_start"],
            measurement: .untilDone(timeout: 30, retryClips: ["retry_no_done", "t5_after_start"]),
            endClips: [],
            waitsForNext: false,
            placementText: "Sit on a sturdy chair. Place your phone on a nearby stable surface within arm's reach, then press Start.",
            positionText: "After the beep, stand up, walk 5 steps, turn around, walk back, and sit down. Then press Done.",
            safetyText: nil
        ),
    ]
}
