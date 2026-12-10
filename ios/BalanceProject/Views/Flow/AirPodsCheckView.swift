//
//  AirPodsCheckView.swift
//  BalanceProject
//

import SwiftUI

struct AirPodsCheckView: View {
    let flow: SessionFlow

    var body: some View {
        VStack(spacing: 24) {
            Text("AirPods Check")
                .font(.largeTitle.bold())
                .padding(.top, 32)

            AirPodsAnimationView(highlightedEar: highlightedEar, animatesPlacement: false)
                .frame(maxWidth: 260)

            switch flow.airpodsStage {
            case .playing(let ear):
                Text(ear == .right ? "Right ear…" : ear == .left ? "Left ear…" : "Listen for a beep in each ear.")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                Spacer()

            case .confirm:
                Text("Did you hear both beeps?")
                    .font(.title2.bold())
                Text("If not, check that both AirPods are charged and connected to your phone.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                Spacer()
                Button { flow.confirmBeeps() } label: {
                    Text("Yes, I heard both").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                Button { flow.replayBeeps() } label: {
                    Text("Play the beeps again").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)

            case .beginning:
                Text("Find a space where you can sit, stand, walk a few steps, and turn around. Stand close to a sturdy table or chair you can use for support.")
                    .font(.title3)
                    .multilineTextAlignment(.center)
                Spacer()
            }
        }
        .padding(24)
    }

    private var highlightedEar: AirPodsAnimationView.Ear? {
        switch flow.airpodsStage {
        case .playing(.left): .left
        case .playing(.right): .right
        default: nil
        }
    }
}
