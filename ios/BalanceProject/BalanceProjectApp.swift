//
//  BalanceProjectApp.swift
//  BalanceProject
//

import SwiftUI
import SwiftData

@main
struct BalanceProjectApp: App {
    var body: some Scene {
        WindowGroup {
            FlowRootView()
        }
        // MotionSession backs the original free-recording screens (SessionView /
        // SessionHistoryView), kept in the project for researcher use.
        .modelContainer(for: [BalanceSession.self, MotionSession.self])
    }
}
