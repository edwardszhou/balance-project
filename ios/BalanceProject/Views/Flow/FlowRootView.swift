//
//  FlowRootView.swift
//  BalanceProject
//
//  Login → Introduction → AirPods check → Tests 1–5 → Completion.
//

import SwiftData
import SwiftUI

struct FlowRootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("participantId") private var participantId = ""

    @State private var uploads: UploadQueue
    @State private var flow: SessionFlow

    init() {
        let uploads = UploadQueue()
        _uploads = State(initialValue: uploads)
        _flow = State(initialValue: SessionFlow(uploads: uploads))
    }

    var body: some View {
        ZStack {
            if participantId.isEmpty {
                LoginView()
                    .transition(.move(edge: .leading))
            } else {
                switch flow.screen {
                case .intro:
                    IntroView(flow: flow, uploads: uploads)
                case .airpodsCheck:
                    AirPodsCheckView(flow: flow)
                case .test(let index):
                    TestView(flow: flow, test: flow.tests[index])
                        .id(index)
                        .transition(.push(from: .trailing))
                case .complete:
                    CompletionView(flow: flow, uploads: uploads)
                }
            }
        }
        .animation(.easeInOut(duration: 0.35), value: participantId.isEmpty)
        .animation(.easeInOut(duration: 0.35), value: flow.screen)
        .onAppear { uploads.start(context: context) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { uploads.flush(context: context) }
        }
    }
}
