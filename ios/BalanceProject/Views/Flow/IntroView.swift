//
//  IntroView.swift
//  BalanceProject
//

import AVFoundation
import Combine
import SwiftData
import SwiftUI

struct IntroView: View {
    let flow: SessionFlow
    let uploads: UploadQueue

    @Environment(\.modelContext) private var context
    @AppStorage("participantId") private var participantId = ""
    @State private var headphones = AudioGuide.bluetoothOutputName
    @State private var confirmLogout = false

    var body: some View {
        VStack(spacing: 20) {
            BalanceTrackTitle()
                .padding(.top, 24)

            Text("Welcome to Balance Track. Please place your AirPods in your ears.")
                .font(.title3)
                .multilineTextAlignment(.center)

            AirPodsAnimationView()
                .frame(maxWidth: 280)
                .padding(.vertical, 8)

            Label("This session takes approximately 5 minutes.", systemImage: "clock")
                .foregroundStyle(.secondary)

            if headphones == nil {
                Label("AirPods not detected. Connect your AirPods before you begin.", systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
            }

            Spacer()

            Button {
                flow.begin(participantId: participantId, context: context)
            } label: {
                Text("Begin").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            footer
        }
        .padding(24)
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: DispatchQueue.main)) { _ in
            headphones = AudioGuide.bluetoothOutputName
        }
        .confirmationDialog("Log out of \(participantId)?", isPresented: $confirmLogout, titleVisibility: .visible) {
            Button("Log Out", role: .destructive) { participantId = "" }
        }
    }

    private var footer: some View {
        HStack {
            Text("ID: \(participantId)")
            Spacer()
            let pending = uploads.pendingCount(context: context)
            if uploads.isUploading {
                Label("Uploading…", systemImage: "arrow.up.circle")
            } else if pending > 0 {
                Label("\(pending) session\(pending == 1 ? "" : "s") waiting to upload", systemImage: "icloud.slash")
            }
            Spacer()
            Button("Log Out") { confirmLogout = true }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
}

