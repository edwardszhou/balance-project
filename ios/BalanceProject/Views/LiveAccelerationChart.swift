//
//  LiveAccelerationChart.swift
//  BalanceProject
//
//  A small chart for one acceleration axis that pans to always show the most
//  recent `LiveMotionState.chartWindow` seconds.
//

import SwiftUI
import Charts

struct LiveAccelerationChart: View {
    let label: String
    let color: Color
    let samples: [AccelerationSample]
    let value: KeyPath<AccelerationSample, Double>
    /// Right edge of the visible window, in seconds since the first sample.
    let now: TimeInterval

    private var window: TimeInterval { LiveMotionState.chartWindow }

    /// Symmetric y range that fits the visible data, at least ±0.1 g, rounded
    /// up to 0.05 g so it doesn't jitter frame to frame.
    private var yLimit: Double {
        let start = now - window
        let peak = samples
            .lazy
            .filter { $0.time >= start }
            .map { abs($0[keyPath: value]) }
            .max() ?? 0
        return max(0.1, (peak / 0.05).rounded(.up) * 0.05)
    }

    var body: some View {
        let limit = yLimit
        VStack(spacing: 4) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(color)
            Chart(samples) { sample in
                LineMark(
                    x: .value("Time", sample.time),
                    y: .value(label, sample[keyPath: value])
                )
                .foregroundStyle(color)
                .lineStyle(StrokeStyle(lineWidth: 1.5))
            }
            .chartXScale(domain: (now - window)...now)
            .chartYScale(domain: -limit...limit)
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks(position: .leading, values: [-limit, 0, limit]) { mark in
                    AxisGridLine()
                    AxisValueLabel {
                        if let v = mark.as(Double.self) {
                            Text(v, format: .number.precision(.fractionLength(2)))
                                .font(.system(size: 8))
                        }
                    }
                }
            }
            .chartPlotStyle { $0.clipped() }
            .transaction { $0.animation = nil }
        }
    }
}
