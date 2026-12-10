//
//  LoginView.swift
//  BalanceProject
//

import SwiftUI

struct LoginView: View {
    @AppStorage("participantId") private var participantId = ""
    @State private var enteredId = ""
    @State private var isChecking = false
    @State private var errorMessage: String?
    @FocusState private var focused: Bool

    private let relay = RelayClient()

    var body: some View {
        VStack(spacing: 28) {
            Spacer()
            BalanceTrackTitle()

            Text("Log in using your ID provided by the researchers.")
                .font(.title3)
                .multilineTextAlignment(.center)

            TextField("Participant ID", text: $enteredId)
                .font(.title2)
                .multilineTextAlignment(.center)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focused)
                .submitLabel(.go)
                .onSubmit(logIn)
                .padding()
                .background(Capsule().fill(Color(.systemGray6)))
                .padding(.horizontal, 40)

            if let errorMessage {
                Text(errorMessage)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
            }

            Button(action: logIn) {
                Group {
                    if isChecking { ProgressView() } else { Text("Log In") }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(.horizontal, 40)
            .disabled(trimmedId.isEmpty || isChecking)

            Spacer()
            Spacer()
        }
        .padding()
        .onAppear { focused = true }
    }

    private var trimmedId: String { enteredId.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func logIn() {
        let id = trimmedId
        guard !id.isEmpty, !isChecking else { return }
        isChecking = true
        errorMessage = nil
        Task {
            defer { isChecking = false }
            do {
                if let status = try await relay.participant(id) {
                    participantId = status.participantId
                } else {
                    errorMessage = "That ID wasn't recognized. Please check it and try again, or contact the research team."
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

struct BalanceTrackTitle: View {
    var body: some View {
        LinearGradient(colors: [.blue, .teal], startPoint: .leading, endPoint: .trailing)
            .mask(
                Text("Balance Track")
                    .font(.system(size: 40, weight: .bold))
            )
            .frame(height: 56)
    }
}
