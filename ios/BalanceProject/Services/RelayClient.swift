//
//  RelayClient.swift
//  BalanceProject
//
//  Talks to the Balance Track relay (backend/), which holds the REDCap API token
//  and forwards sessions to REDCap. The app never talks to REDCap directly.
//

import Foundation

struct ParticipantStatus: Decodable {
    let participantId: String
    let nextSessionNumber: Int
}

struct UploadReceipt: Decodable {
    /// "forwarded": already in REDCap. "queued": the relay stored it and will retry REDCap.
    let status: String
    let sessionNumber: Int?
}

enum RelayError: LocalizedError {
    case unreachable(Error)
    case server(status: Int, message: String?)

    var errorDescription: String? {
        switch self {
        case .unreachable: "Couldn't reach the Balance Track server. Check your internet connection."
        case .server(let status, let message): message ?? "Server error (\(status))."
        }
    }
}

struct RelayClient {
    var baseURL: URL = AppConfig.relayURL
    var apiKey: String? = AppConfig.relayAPIKey

    /// Returns nil if the researchers have not registered this ID.
    func participant(_ id: String) async throws -> ParticipantStatus? {
        let url = baseURL.appending(path: "participants").appending(path: id)
        let (data, response) = try await send(URLRequest(url: url, timeoutInterval: 15), body: nil)
        if response.statusCode == 404 { return nil }
        try check(response, data)
        return try JSONDecoder().decode(ParticipantStatus.self, from: data)
    }

    /// Uploads a finished session: a `metadata` JSON part plus one CSV part per recorded test.
    func upload(_ session: BalanceSession) async throws -> UploadReceipt {
        let boundary = "BalanceTrack-\(UUID().uuidString)"
        var body = Data()

        func part(name: String, fileName: String? = nil, type: String, data: Data) {
            body.append("--\(boundary)\r\n")
            var disposition = "Content-Disposition: form-data; name=\"\(name)\""
            if let fileName { disposition += "; filename=\"\(fileName)\"" }
            body.append(disposition + "\r\n")
            body.append("Content-Type: \(type)\r\n\r\n")
            body.append(data)
            body.append("\r\n")
        }

        part(name: "metadata", type: "application/json", data: try UploadMetadata.encode(session))
        for trial in session.trials {
            guard let fileName = trial.csvFileName else { continue }
            let file = try Data(contentsOf: session.directory.appendingPathComponent(fileName))
            part(name: trial.testId, fileName: fileName, type: "text/csv", data: file)
        }
        body.append("--\(boundary)--\r\n")

        var request = URLRequest(url: baseURL.appending(path: "sessions"), timeoutInterval: 120)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        let (data, response) = try await send(request, body: body)
        try check(response, data)
        return try JSONDecoder().decode(UploadReceipt.self, from: data)
    }

    // MARK: Helpers

    private func send(_ request: URLRequest, body: Data?) async throws -> (Data, HTTPURLResponse) {
        var request = request
        if let apiKey { request.setValue(apiKey, forHTTPHeaderField: "X-API-Key") }
        do {
            let (data, response) = if let body {
                try await URLSession.shared.upload(for: request, from: body)
            } else {
                try await URLSession.shared.data(for: request)
            }
            guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            return (data, http)
        } catch {
            throw RelayError.unreachable(error)
        }
    }

    private func check(_ response: HTTPURLResponse, _ data: Data) throws {
        guard !(200..<300).contains(response.statusCode) else { return }
        struct Message: Decodable { let message: String }
        let message = try? JSONDecoder().decode(Message.self, from: data).message
        throw RelayError.server(status: response.statusCode, message: message)
    }
}

/// The JSON the relay receives alongside the CSV files. See backend/relay/validate.js.
private struct UploadMetadata: Encodable {
    let sessionUuid: UUID
    let participantId: String
    let sessionNumberHint: Int?
    let startDate: Date
    let endDate: Date
    let timeZone: String
    let isComplete: Bool
    let appVersion: String
    let deviceModel: String
    let headphones: String?
    let trials: [TrialSummary]

    static func encode(_ session: BalanceSession) throws -> Data {
        let metadata = UploadMetadata(
            sessionUuid: session.id,
            participantId: session.participantId,
            sessionNumberHint: session.sessionNumber,
            startDate: session.startDate,
            endDate: session.endDate ?? Date(),
            timeZone: TimeZone.current.identifier,
            isComplete: session.isComplete,
            appVersion: session.appVersion,
            deviceModel: session.deviceModel,
            headphones: session.headphones,
            trials: session.trials
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
        }
        return try encoder.encode(metadata)
    }
}

private extension Data {
    mutating func append(_ string: String) { append(Data(string.utf8)) }
}
