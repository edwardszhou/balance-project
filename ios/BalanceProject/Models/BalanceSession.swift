//
//  BalanceSession.swift
//  BalanceProject
//
//  One guided Balance Track session: the five tests a participant does in a
//  sitting. Motion data for each test is written to a CSV file on disk as soon
//  as the test ends; this model holds the metadata and the upload state.
//

import Foundation
import SwiftData
import UIKit

@Model
final class BalanceSession {
    @Attribute(.unique) var id: UUID = UUID()
    var participantId: String = ""
    /// Provisional until the relay confirms it; the server's count is authoritative.
    var sessionNumber: Int?
    var startDate: Date = Date()
    var endDate: Date?
    /// False when the session was interrupted (app closed, participant stopped early).
    var isComplete: Bool = false

    var appVersion: String = AppConfig.appVersion
    var deviceModel: String = AppConfig.deviceModel
    var headphones: String?

    var trials: [TrialSummary] = []

    var uploadStatusRaw: String = UploadStatus.pending.rawValue
    var uploadAttempts: Int = 0
    var lastUploadError: String?
    var uploadedAt: Date?

    init(participantId: String) {
        self.participantId = participantId
    }

    var uploadStatus: UploadStatus {
        get { UploadStatus(rawValue: uploadStatusRaw) ?? .pending }
        set { uploadStatusRaw = newValue.rawValue }
    }

    /// Directory that holds this session's per-test CSV files.
    var directory: URL { Self.storageRoot.appendingPathComponent(id.uuidString, isDirectory: true) }

    static var storageRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("BalanceSessions", isDirectory: true)
    }

    func upsert(_ trial: TrialSummary) {
        if let index = trials.firstIndex(where: { $0.testId == trial.testId }) {
            trials[index] = trial
        } else {
            trials.append(trial)
        }
    }
}

enum UploadStatus: String, Codable {
    case pending      // finished on the phone, not yet accepted by the relay
    case uploading
    case uploaded     // the relay has it (it forwards to REDCap and retries on its own)
}

enum TrialStatus: String, Codable {
    case completed
    case skipped
    /// Tests 4 and 5: "Done" was never pressed within the allowed attempts.
    case timedOut = "timed_out"
}

struct TrialEvent: Codable, Hashable {
    enum Kind: String, Codable {
        case startPressed = "start_pressed"
        case countdownStart = "countdown_start"
        case startBeep = "start_beep"
        case endBeep = "end_beep"
        case donePressed = "done_pressed"
        case timeout
        case skipped
    }

    let kind: Kind
    /// Wall-clock time on the same clock as the motion samples' `timestamp`.
    /// Beep times are corrected for audio output latency (Bluetooth adds ~150–250 ms).
    let time: Date
    let attempt: Int
}

struct TrialSummary: Codable, Identifiable, Hashable {
    var id: String { testId }

    let testId: String
    let number: Int
    let name: String
    var status: TrialStatus
    var attempts: Int = 1
    var startDate: Date?
    var endDate: Date?
    var events: [TrialEvent] = []
    var csvFileName: String?
    var airpodsSamples: Int = 0
    var phoneSamples: Int = 0

    /// Seconds from the (last) start beep to the end beep or "Done" press.
    var measuredDuration: TimeInterval? {
        guard let start = events.last(where: { $0.kind == .startBeep }),
              let end = events.last(where: { [.endBeep, .donePressed].contains($0.kind) }),
              end.time > start.time
        else { return nil }
        return end.time.timeIntervalSince(start.time)
    }
}
