//
//  MotionRecorder.swift
//  BalanceProject
//
//  Records AirPods and iPhone motion for one test.
//

import CoreMotion
import Foundation

@MainActor
final class MotionRecorder {
    private let airpodsMotion = AirpodsMotionService()
    private let phoneMotion = PhoneMotionService()

    private var airpods: [MotionDatapoint] = []
    private var phone: [MotionDatapoint] = []
    private(set) var isRecording = false

    var airpodsSampleCount: Int { airpods.count }

    init() {
        airpodsMotion.onUpdate = { [weak self] data, timing in
            let datapoint = MotionDatapoint(data, timing: timing, source: .airpods)
            Task { @MainActor in
                guard let self, self.isRecording else { return }
                self.airpods.append(datapoint)
            }
        }
        phoneMotion.onUpdate = { [weak self] data, timing in
            let datapoint = MotionDatapoint(data, timing: timing, source: .phone)
            Task { @MainActor in
                guard let self, self.isRecording else { return }
                self.phone.append(datapoint)
            }
        }
    }

    func start() {
        guard !isRecording else { return }
        airpods.removeAll(keepingCapacity: true)
        phone.removeAll(keepingCapacity: true)
        isRecording = true
        airpodsMotion.startTracking()
        phoneMotion.startTracking()
    }

    /// Stops recording and returns everything captured since `start()`.
    func stop() -> (airpods: [MotionDatapoint], phone: [MotionDatapoint]) {
        guard isRecording else { return ([], []) }
        isRecording = false
        airpodsMotion.stopTracking()
        phoneMotion.stopTracking()
        let result = (airpods, phone)
        airpods = []
        phone = []
        return result
    }
}
