//
//  SessionView.swift
//  BalanceProject
//

import SwiftUI
import SwiftData

struct SessionView: View {
    @Environment(\.modelContext) private var context

    @State private var viewModel = SessionViewModel()
    
    @State private var showNamePrompt = false
    @State private var pendingSession: MotionSession?
    @State private var sessionName = ""
    
    var body: some View {
        NavigationStack {
            VStack {
                LinearGradient(
                    colors: [.blue, .teal],
                    startPoint: .leading,
                    endPoint: .trailing
                ).mask(
                    Text("The Balance App")
                        .font(.system(size: 36, weight: .bold))
                ).frame(maxHeight: 80)
            }
            .padding(24)
            .toolbar {
                NavigationLink("History") {
                    SessionHistoryView()
                }
            }
            Spacer()
            TabView {
                MotionDataView(
                    title: "Airpods Motion",
                    imageSystemName: "airpodspro",
                    isRecording: viewModel.isRecording,
                    live: viewModel.airpodsLive
                )
                MotionDataView(
                    title: "iPhone Motion",
                    imageSystemName: "iphone.motion",
                    isRecording: viewModel.isRecording,
                    live: viewModel.phoneLive
                )
            }
            .tabViewStyle(.page)
            .indexViewStyle(.page(backgroundDisplayMode: .always))
            .frame(maxHeight: .infinity)
            Spacer()
            HStack{
                if !viewModel.isRecording {
                    Button {
                        viewModel.startSession()
                    } label: {
                        Text("Start Session")
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Button(role: .cancel) {
                        if let session = viewModel.endSession() {
                            pendingSession = session
                            showNamePrompt = true
                        }
                    } label: {
                        Text("End Session")
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(24)
        }
        .alert("Name Session", isPresented: $showNamePrompt) {
            TextField("Name", text: $sessionName)
            Button("Save") {
                guard let session = pendingSession else { return }
                pendingSession = nil
                session.name = sessionName
                
                context.insert(session)
                do {
                    try context.save()
                } catch {
                    print("Failed to save session: \(error)")
                }
                viewModel.uploadSession(session)
                    
                sessionName = ""
            }
            Button("Cancel", role: .cancel) {
                sessionName = ""
                pendingSession = nil
            }
        }
    }
}

struct MotionDataView: View {
    let title: String
    let imageSystemName: String
    let isRecording: Bool
    let live: LiveMotionState

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Image(systemName: imageSystemName)
                    .foregroundColor(.blue)
                Text(title)
                    .font(.headline)
                Spacer()
                Label(isRecording ? "Recording" : "Not recording",
                      systemImage: isRecording ? "record.circle.fill" : "pause.circle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isRecording ? .red : .secondary)
            }

            // Motion arrives at up to 100 Hz; redraw at most ~30 fps, and only
            // while recording (the last frame stays visible after stopping).
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isRecording)) { context in
                liveContent(now: context.date)
            }
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 24)
                .fill(Color(UIColor.systemGray6))
        )
        .padding(.horizontal)
        .padding(.bottom, 44) // room for the page indicator
    }

    @ViewBuilder
    private func liveContent(now date: Date) -> some View {
        let samples = live.samples
        let now = live.origin.map { date.timeIntervalSince($0) } ?? 0
        let angles = live.angles

        VStack(spacing: 8) {
            OrientationSphereView(orientation: live.orientation)
                .frame(maxWidth: .infinity, minHeight: 200, maxHeight: .infinity)
                .overlay(alignment: .bottom) {
                    if !live.hasData {
                        Text(isRecording ? "Waiting for motion data…" : "Start a session to see live motion")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

            HStack(spacing: 16) {
                angleText("Pitch", angles.pitch)
                angleText("Roll", angles.roll)
                angleText("Yaw", angles.yaw)
            }
            .font(.caption.monospacedDigit())

            Text("Acceleration (g), last \(Int(LiveMotionState.chartWindow)) s")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 8) {
                LiveAccelerationChart(label: "X", color: Color(OrientationSphereView.xColor),
                                      samples: samples, value: \.x, now: now)
                LiveAccelerationChart(label: "Y", color: Color(OrientationSphereView.yColor),
                                      samples: samples, value: \.y, now: now)
                LiveAccelerationChart(label: "Z", color: Color(OrientationSphereView.zColor),
                                      samples: samples, value: \.z, now: now)
            }
            .frame(height: 110)

            Text("Sample rate: \(live.sampleRateHz, specifier: "%.1f") Hz")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func angleText(_ name: String, _ radians: Double) -> some View {
        Text("\(name) \(radians * 180 / .pi, specifier: "%+6.1f")°")
    }
}

#Preview {
    SessionView()
}

