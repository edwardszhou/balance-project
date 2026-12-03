//
//  LiveMotionState.swift
//  BalanceProject
//
//  Rolling, in-memory view of the most recent motion samples for one source,
//  used only to drive the live recording UI (orientation sphere + charts).
//
//  Properties are intentionally NOT observed: motion arrives at up to 100 Hz,
//  and the live views pull from this object on a ~30 fps TimelineView instead
//  of re-rendering on every sample.
//

import Foundation
import simd

struct AccelerationSample: Identifiable {
    let id: Int
    /// Seconds since the first sample of the current recording.
    let time: TimeInterval
    let x: Double
    let y: Double
    let z: Double
}

struct EulerAngles {
    var pitch: Double = 0
    var roll: Double = 0
    var yaw: Double = 0
}

@MainActor
final class LiveMotionState {
    /// Length of the panning chart window, in seconds.
    static let chartWindow: TimeInterval = 3

    /// Attitude in the CoreMotion reference frame (Z up).
    private(set) var orientation = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
    private(set) var angles = EulerAngles()
    private(set) var samples: [AccelerationSample] = []
    private(set) var sampleRateHz: Double = 0
    /// Wall-clock time of the first sample; sample times are relative to this.
    private(set) var origin: Date?

    private var nextID = 0

    var hasData: Bool { origin != nil }

    func append(
        timestamp: Date,
        orientation: simd_quatf,
        angles: EulerAngles,
        acceleration: SIMD3<Double>,
        sampleRateHz: Double
    ) {
        let origin = self.origin ?? timestamp
        self.origin = origin

        self.orientation = orientation
        self.angles = angles
        self.sampleRateHz = sampleRateHz

        let t = timestamp.timeIntervalSince(origin)
        samples.append(AccelerationSample(
            id: nextID, time: t,
            x: acceleration.x, y: acceleration.y, z: acceleration.z
        ))
        nextID += 1

        // Keep a little slack beyond the visible window so the line runs off
        // the left edge instead of ending abruptly.
        let cutoff = t - Self.chartWindow - 0.5
        if let firstKept = samples.firstIndex(where: { $0.time >= cutoff }), firstKept > 0 {
            samples.removeFirst(firstKept)
        }
    }

    func reset() {
        orientation = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        angles = EulerAngles()
        samples.removeAll()
        sampleRateHz = 0
        origin = nil
        nextID = 0
    }
}
