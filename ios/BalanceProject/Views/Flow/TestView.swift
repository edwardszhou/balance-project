//
//  TestView.swift
//  BalanceProject
//
//  One screen per test. Buttons are large because the phone is on a table and
//  the participant reaches for it between tests.
//

import SwiftUI

struct TestView: View {
    let flow: SessionFlow
    let test: TestDefinition

    @State private var confirmSkip = false
    @State private var confirmEnd = false

    var body: some View {
        VStack(spacing: 20) {
            header

            Spacer(minLength: 0)
            centerContent
            Spacer(minLength: 0)

            if let safety = test.safetyText, showsSafety {
                Label(safety, systemImage: "exclamationmark.shield")
                    .font(.callout)
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.orange.opacity(0.12)))
            }

            actionButton
        }
        .padding(24)
        .confirmationDialog("Skip this test?", isPresented: $confirmSkip, titleVisibility: .visible) {
            Button("Skip Test", role: .destructive) { flow.skipCurrentTest() }
        } message: {
            Text("The session will continue with the next test.")
        }
        .confirmationDialog("End today's session?", isPresented: $confirmEnd, titleVisibility: .visible) {
            Button("End Session", role: .destructive) { flow.endSessionEarly() }
        } message: {
            Text("Tests you've already completed will still be saved and uploaded.")
        }
    }

    // MARK: Pieces

    private var header: some View {
        VStack(spacing: 6) {
            HStack {
                Text("Test \(test.number) of \(flow.tests.count)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Menu {
                    Button("Skip This Test", systemImage: "forward") { confirmSkip = true }
                    Button("End Session", systemImage: "xmark.circle", role: .destructive) { confirmEnd = true }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title2)
                }
                .accessibilityLabel("Test options")
            }
            ProgressView(value: Double(test.number - 1), total: Double(flow.tests.count))
            Text(test.name)
                .font(.title.bold())
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
        }
    }

    @ViewBuilder
    private var centerContent: some View {
        switch flow.testStage {
        case .instructions:
            instruction(icon: "iphone.gen3", test.placementText)

        case .preparing, .retrying:
            VStack(spacing: 16) {
                if case .retrying = flow.testStage {
                    Text("It looks like you did not press “Done”. Let’s try that again.")
                        .font(.headline)
                        .foregroundStyle(.orange)
                        .multilineTextAlignment(.center)
                }
                instruction(icon: "figure.stand", test.positionText)
                RecordingBadge()
            }

        case .countdown(let value):
            Text("\(value)")
                .font(.system(size: 160, weight: .bold, design: .rounded))
                .contentTransition(.numericText(countsDown: true))
                .animation(.snappy, value: value)

        case .measuring(let beepAt, let endsAt, _):
            VStack(spacing: 12) {
                TimelineView(.periodic(from: .now, by: 0.1)) { context in
                    let value = endsAt.map { max(0, $0.timeIntervalSince(context.date)) }
                        ?? max(0, context.date.timeIntervalSince(beepAt))
                    Text(String(format: "%.0f", value.rounded(endsAt == nil ? .down : .up)))
                        .font(.system(size: 120, weight: .bold, design: .rounded).monospacedDigit())
                }
                Text(endsAt == nil ? "seconds" : "seconds left")
                    .foregroundStyle(.secondary)
                RecordingBadge()
            }

        case .finished:
            VStack(spacing: 16) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 72))
                    .foregroundStyle(.green)
                if test.waitsForNext {
                    Text("Ready for the next test?")
                        .font(.title2.bold())
                }
            }
        }
    }

    @ViewBuilder
    private var actionButton: some View {
        switch flow.testStage {
        case .instructions:
            bigButton("Start", color: .blue) { flow.pressStart() }
        case .measuring(_, .none, _):
            bigButton("Done", color: .green) { flow.pressDone() }
        case .finished where test.waitsForNext:
            bigButton("Next", color: .blue) { flow.pressNext() }
        default:
            // Keep the layout steady while nothing can be pressed.
            bigButton(" ", color: .clear) {}.hidden()
        }
    }

    private var showsSafety: Bool {
        switch flow.testStage {
        case .finished: false
        default: true
        }
    }

    private func instruction(icon: String, _ text: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 56))
                .foregroundStyle(.blue)
            Text(text)
                .font(.title3)
                .multilineTextAlignment(.center)
        }
    }

    private func bigButton(_ title: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.title.bold())
                .frame(maxWidth: .infinity, minHeight: 72)
        }
        .buttonStyle(.borderedProminent)
        .tint(color)
    }
}

private struct RecordingBadge: View {
    var body: some View {
        Label("Recording", systemImage: "record.circle.fill")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.red)
            .symbolEffect(.pulse)
    }
}
