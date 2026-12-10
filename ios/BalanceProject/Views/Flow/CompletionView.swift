//
//  CompletionView.swift
//  BalanceProject
//

import SwiftUI

struct CompletionView: View {
    let flow: SessionFlow
    let uploads: UploadQueue

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 80))
                .foregroundStyle(.green)
                .padding(.top, 40)

            if flow.session?.isComplete == true {
                Text("Great job!")
                    .font(.largeTitle.bold())
                Text("You've completed today's balance session. Thank you for taking the time to do this — we'll see you tomorrow!")
                    .font(.title3)
                    .multilineTextAlignment(.center)
            } else {
                Text("Session ended")
                    .font(.largeTitle.bold())
                Text("Thank you. The tests you completed have been saved.")
                    .font(.title3)
                    .multilineTextAlignment(.center)
            }

            if let session = flow.session {
                summary(session)
                uploadStatus(session)
            }

            Spacer()

            Button { flow.finish() } label: {
                Text("Close").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(24)
    }

    private func summary(_ session: BalanceSession) -> some View {
        VStack(spacing: 10) {
            ForEach(session.trials) { trial in
                HStack {
                    Text("\(trial.number). \(trial.name)")
                    Spacer()
                    switch trial.status {
                    case .completed:
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    case .skipped:
                        Text("Skipped").foregroundStyle(.secondary)
                    case .timedOut:
                        Text("Not finished").foregroundStyle(.orange)
                    }
                }
                .font(.callout)
            }
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(.systemGray6)))
    }

    @ViewBuilder
    private func uploadStatus(_ session: BalanceSession) -> some View {
        Group {
            switch session.uploadStatus {
            case .uploaded:
                Label("Uploaded", systemImage: "checkmark.icloud")
            case .uploading:
                Label("Uploading…", systemImage: "arrow.up.circle")
            case .pending where uploads.isUploading:
                Label("Uploading…", systemImage: "arrow.up.circle")
            case .pending:
                Label("Will upload when you're online", systemImage: "icloud.slash")
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
}
