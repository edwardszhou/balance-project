//
//  AirPodsAnimationView.swift
//  BalanceProject
//
//  A blank-faced head with AirPods sliding into each ear, looping. When
//  `highlightedEar` is set (during the beep check), that ear pulses instead.
//

import SwiftUI

struct AirPodsAnimationView: View {
    enum Ear { case left, right }

    var highlightedEar: Ear? = nil
    /// When false the AirPods sit in the ears (used during the beep check).
    var animatesPlacement = true

    @State private var inserted = false

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let headWidth = size * 0.5
            let headHeight = size * 0.62
            let earOffset = headWidth / 2 + size * 0.02
            let travel = animatesPlacement && !inserted ? size * 0.22 : 0

            ZStack {
                // Head and neck
                Capsule()
                    .fill(Color(.systemGray5))
                    .frame(width: headWidth * 0.42, height: headHeight * 0.4)
                    .offset(y: headHeight * 0.55)
                Ellipse()
                    .fill(Color(.systemGray5))
                    .overlay(Ellipse().stroke(Color(.systemGray3), lineWidth: 2))
                    .frame(width: headWidth, height: headHeight)

                // Ears
                ear(size: size, highlighted: highlightedEar == .right)
                    .offset(x: -earOffset)          // participant's right ear is on our left
                ear(size: size, highlighted: highlightedEar == .left)
                    .offset(x: earOffset)

                // AirPods
                Image(systemName: "airpodpro.left")
                    .font(.system(size: size * 0.11))
                    .foregroundStyle(.primary)
                    .offset(x: -earOffset - size * 0.03 - travel, y: size * 0.03)
                Image(systemName: "airpodpro.right")
                    .font(.system(size: size * 0.11))
                    .foregroundStyle(.primary)
                    .offset(x: earOffset + size * 0.03 + travel, y: size * 0.03)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityLabel("Animation of AirPods being placed in both ears")
        .onAppear {
            guard animatesPlacement else { return }
            withAnimation(.easeInOut(duration: 1.4).delay(0.4).repeatForever(autoreverses: true)) {
                inserted = true
            }
        }
    }

    private func ear(size: CGFloat, highlighted: Bool) -> some View {
        Ellipse()
            .fill(highlighted ? Color.blue : Color(.systemGray4))
            .frame(width: size * 0.07, height: size * 0.13)
            .scaleEffect(highlighted ? 1.25 : 1)
            .shadow(color: highlighted ? .blue.opacity(0.6) : .clear, radius: 12)
            .animation(.easeInOut(duration: 0.25), value: highlighted)
    }
}

#Preview {
    AirPodsAnimationView().padding(40)
}
