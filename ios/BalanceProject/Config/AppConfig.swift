//
//  AppConfig.swift
//  BalanceProject
//

import Foundation

enum AppConfig {
    /// Base URL of the Balance Track relay (backend/). Set `BalanceRelayURL` in Info.plist.
    /// `localhost` only works in the Simulator; on a phone use the Mac's LAN address
    /// for local testing, and the NYU-hosted HTTPS address in production.
    static var relayURL: URL {
        let raw = Bundle.main.object(forInfoDictionaryKey: "BalanceRelayURL") as? String
        return URL(string: raw ?? "") ?? URL(string: "http://localhost:3000")!
    }

    /// Optional shared key the relay can require (`APP_API_KEY` on the server).
    static var relayAPIKey: String? {
        let key = Bundle.main.object(forInfoDictionaryKey: "BalanceRelayAPIKey") as? String
        return (key?.isEmpty ?? true) ? nil : key
    }

    static var appVersion: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(version) (\(build))"
    }

    /// Hardware identifier such as "iPhone16,1".
    static var deviceModel: String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { buffer in
            String(decoding: buffer.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
    }

    /// Tests 4 and 5 restart when "Done" is not pressed in time; after this many
    /// attempts the test is recorded as timed out and the session moves on.
    static let maxDoneAttempts = 3
}
