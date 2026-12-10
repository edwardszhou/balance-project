//
//  UploadQueue.swift
//  BalanceProject
//
//  Sends finished sessions to the relay and keeps retrying until it accepts them:
//  after each session, on launch, when the app returns to the foreground and when
//  the network comes back. Local CSVs are deleted only once the relay has the data.
//

import Foundation
import Network
import Observation
import SwiftData
import UIKit

@Observable
@MainActor
final class UploadQueue {
    private(set) var isUploading = false
    private(set) var lastError: String?

    @ObservationIgnored private let relay = RelayClient()
    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private var context: ModelContext?

    func start(context: ModelContext) {
        guard self.context == nil else { return }
        self.context = context
        recoverInterruptedSessions(context: context)

        monitor.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            Task { @MainActor in
                guard let self, let context = self.context else { return }
                self.flush(context: context)
            }
        }
        monitor.start(queue: DispatchQueue(label: "UploadQueue.network"))
        flush(context: context)
    }

    func flush(context: ModelContext) {
        guard !isUploading else { return }
        isUploading = true
        Task {
            defer { isUploading = false }
            await uploadPending(context: context)
        }
    }

    func pendingCount(context: ModelContext) -> Int {
        (try? context.fetchCount(Self.pendingDescriptor)) ?? 0
    }

    // MARK: Private

    private static var pendingDescriptor: FetchDescriptor<BalanceSession> {
        let uploaded = UploadStatus.uploaded.rawValue
        return FetchDescriptor<BalanceSession>(
            predicate: #Predicate { $0.endDate != nil && $0.uploadStatusRaw != uploaded },
            sortBy: [SortDescriptor(\.startDate)]
        )
    }

    private func uploadPending(context: ModelContext) async {
        guard let sessions = try? context.fetch(Self.pendingDescriptor), !sessions.isEmpty else { return }

        // Ask iOS for extra time so an upload started as the app is closed can finish.
        let background = UIApplication.shared.beginBackgroundTask(withName: "BalanceTrackUpload")
        defer { UIApplication.shared.endBackgroundTask(background) }

        for session in sessions {
            session.uploadStatus = .uploading
            session.uploadAttempts += 1
            do {
                let receipt = try await relay.upload(session)
                session.uploadStatus = .uploaded
                session.uploadedAt = Date()
                session.lastUploadError = nil
                if let number = receipt.sessionNumber { session.sessionNumber = number }
                try? FileManager.default.removeItem(at: session.directory)
                lastError = nil
            } catch {
                session.uploadStatus = .pending
                session.lastUploadError = error.localizedDescription
                lastError = error.localizedDescription
                try? context.save()
                return   // likely offline; stop and wait for the next trigger
            }
            try? context.save()
        }
    }

    /// Sessions that never got an end date were interrupted (app closed or crashed).
    /// Close them out so whatever was recorded still gets uploaded.
    private func recoverInterruptedSessions(context: ModelContext) {
        let descriptor = FetchDescriptor<BalanceSession>(predicate: #Predicate { $0.endDate == nil })
        guard let sessions = try? context.fetch(descriptor) else { return }
        for session in sessions {
            session.endDate = session.trials.compactMap(\.endDate).max() ?? session.startDate
            session.isComplete = false
        }
        try? context.save()
    }
}
