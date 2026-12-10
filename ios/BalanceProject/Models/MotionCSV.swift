//
//  MotionCSV.swift
//  BalanceProject
//
//  The CSV layout shared by the manual export and the per-test files uploaded
//  to REDCap. Keep the columns stable: the Streamlit analysis portal reads them.
//

import Foundation

enum MotionCSV {
    static let header = [
        "source",
        "timestamp",
        "timestampEpoch",
        "deltaTime",
        "hz",
        "angle_pitch",
        "angle_roll",
        "angle_yaw",
        "rotation_rate_x",
        "rotation_rate_y",
        "rotation_rate_z",
        "accel_x",
        "accel_y",
        "accel_z"
    ].joined(separator: ",")

    private static let number = FloatingPointFormatStyle<Double>
        .number
        .precision(.fractionLength(6))
        .grouping(.never)
        .locale(Locale(identifier: "en_US_POSIX"))

    private static let iso = Date.ISO8601FormatStyle()
        .year().month().day()
        .timeZone(separator: .omitted)
        .time(includingFractionalSeconds: true)
        .timeSeparator(.colon)

    static func row(_ datapoint: MotionDatapoint) -> String {
        [
            datapoint.source.rawValue,
            datapoint.timing.timestamp.formatted(iso),
            String(datapoint.timing.timestampEpoch),
            datapoint.timing.deltaTime.formatted(number),
            datapoint.timing.sampleRateHz.formatted(number),
            datapoint.anglePitch.formatted(number),
            datapoint.angleRoll.formatted(number),
            datapoint.angleYaw.formatted(number),
            datapoint.rotationRateX.formatted(number),
            datapoint.rotationRateY.formatted(number),
            datapoint.rotationRateZ.formatted(number),
            datapoint.accelerationX.formatted(number),
            datapoint.accelerationY.formatted(number),
            datapoint.accelerationZ.formatted(number),
        ].joined(separator: ",")
    }

    /// Writes AirPods rows followed by phone rows, matching the manual export.
    static func write(airpods: [MotionDatapoint], phone: [MotionDatapoint], to url: URL) throws {
        var csv = header + "\n"
        csv.reserveCapacity((airpods.count + phone.count) * 160)
        for datapoint in airpods { csv += row(datapoint) + "\n" }
        for datapoint in phone { csv += row(datapoint) + "\n" }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try csv.write(to: url, atomically: true, encoding: .utf8)
    }
}
