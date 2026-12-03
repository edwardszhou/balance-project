//
//  SimulatedMotionFeed.swift
//  BalanceProject
//
//  The iOS Simulator (and Xcode Previews) have no motion hardware. This feed
//  pushes synthetic head-sway data into the live UI so the recording screen
//  can be developed without a device. It never writes to the recorded session.
//

#if targetEnvironment(simulator)
import Foundation
import simd

@MainActor
final class SimulatedMotionFeed {
    private var task: Task<Void, Never>?

    func start(airpods: LiveMotionState, phone: LiveMotionState) {
        stop()
        task = Task { @MainActor in
            let start = Date()
            var tick = 0
            while !Task.isCancelled {
                let now = Date()
                let t = now.timeIntervalSince(start)

                // AirPods report at ~25 Hz, the phone at ~100 Hz.
                if tick % 4 == 0 {
                    Self.push(into: airpods, now: now, t: t, phase: 0, hz: 25)
                }
                Self.push(into: phone, now: now, t: t, phase: 1.3, hz: 100)

                tick += 1
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    private static func push(into state: LiveMotionState, now: Date, t: Double, phase: Double, hz: Double) {
        let pitch = 0.30 * sin(0.9 * t + phase)
        let roll = 0.20 * sin(0.6 * t + 1.0 + phase)
        let yaw = 0.50 * sin(0.25 * t + phase)

        // Yaw about Z, then pitch about X, then roll about Y (CoreMotion frame).
        let q = simd_quatf(angle: Float(yaw), axis: [0, 0, 1])
            * simd_quatf(angle: Float(pitch), axis: [1, 0, 0])
            * simd_quatf(angle: Float(roll), axis: [0, 1, 0])

        let accel = SIMD3<Double>(
            0.04 * sin(2.1 * t + phase) + Double.random(in: -0.01...0.01),
            0.03 * sin(1.4 * t + 0.5 + phase) + Double.random(in: -0.01...0.01),
            0.05 * sin(3.0 * t + 1.0 + phase) + Double.random(in: -0.01...0.01)
        )

        state.append(
            timestamp: now,
            orientation: q,
            angles: EulerAngles(pitch: pitch, roll: roll, yaw: yaw),
            acceleration: accel,
            sampleRateHz: hz
        )
    }
}
#endif
