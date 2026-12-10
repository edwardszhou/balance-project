//
//  AudioGuide.swift
//  BalanceProject
//
//  Plays the recorded voice prompts and beeps through AirPods. Clips are
//  defined in Resources/Voice2/voice_clips.json: each one is a whole recording
//  or a slice of one, and can carry named marks (a beep, a countdown number)
//  whose moment of reaching the ear the caller can read or be told about.
//
//  Playback is stereo so the ear-check beeps recorded into one channel stay in
//  that ear. All playback is cancellable: cancelling the calling Task stops the
//  audio immediately.
//

import AVFoundation
import Foundation

/// One entry of voice_clips.json.
struct VoiceClip: Decodable {
    let id: String
    let file: String
    let start: Double?
    let end: Double?
    /// Moments in the file, in seconds from the start of the file.
    let marks: [String: Double]?
    /// Spoken by the system voice only when the file is missing.
    let text: String

    var startTime: Double { start ?? 0 }
}

@MainActor
final class AudioGuide {

    /// A clip that has played. `time(of:)` says when one of its marks reached the ear.
    struct Playback {
        /// When the clip's first sample reached the ear, corrected for output latency.
        let heardAt: Date
        fileprivate let clip: VoiceClip?

        func time(of mark: String) -> Date? {
            guard let clip, let offset = clip.marks?[mark] else { return nil }
            return heardAt.addingTimeInterval(offset - clip.startTime)
        }
    }

    private let engine = AVAudioEngine()
    private let voiceNode = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
    private let speech = SpeechFallback()
    private let clips: [String: VoiceClip]
    /// Decoded short clips (countdown, beeps), which play repeatedly.
    private var cachedBuffers: [String: AVAudioPCMBuffer] = [:]

    /// Lead time between scheduling a clip and its start, so the start time is known exactly.
    private let scheduleLead: TimeInterval = 0.05

    init() {
        clips = Self.loadClips()
        engine.attach(voiceNode)
        engine.connect(voiceNode, to: engine.mainMixerNode, format: format)
    }

    // MARK: Session

    func activate() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .spokenAudio)
            try session.setActive(true)
            if !engine.isRunning { try engine.start() }
        } catch {
            print("AudioGuide: failed to start audio: \(error)")
        }
    }

    func deactivate() {
        stop()
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func stop() {
        voiceNode.stop()
        speech.stop()
    }

    /// Name of the current Bluetooth output (e.g. "Josh's AirPods Pro"), or nil
    /// when audio is going to the phone speaker or wired headphones.
    static var bluetoothOutputName: String? {
        let bluetooth: Set<AVAudioSession.Port> = [.bluetoothA2DP, .bluetoothLE, .bluetoothHFP]
        return AVAudioSession.sharedInstance().currentRoute.outputs
            .first { bluetooth.contains($0.portType) }?
            .portName
    }

    // MARK: Playback

    func play(_ ids: [String]) async throws {
        for id in ids {
            try await play(id)
        }
    }

    /// Plays a clip to the end. `onMark` is called with each of the clip's marks
    /// as it reaches the ear.
    @discardableResult
    func play(_ id: String, onMark: ((String) -> Void)? = nil) async throws -> Playback {
        try Task.checkCancellation()
        ensureRunning()

        guard let clip = clips[id], let buffer = buffer(for: clip) else {
            print("AudioGuide: clip '\(id)' missing or unreadable; using speech fallback")
            let heardAt = Date()
            try await speech.speak(clips[id]?.text ?? id)
            return Playback(heardAt: heardAt, clip: nil)
        }

        // Start at a set host time so the moment each sample is heard is known.
        let node = voiceNode
        node.stop()
        let startTime = AVAudioTime(hostTime: mach_absolute_time() + AVAudioTime.hostTime(forSeconds: scheduleLead))
        let playback = Playback(
            heardAt: Date().addingTimeInterval(scheduleLead + AVAudioSession.sharedInstance().outputLatency),
            clip: clip
        )

        let markTask = onMark.map { handler in
            Task { @MainActor in
                let marks = (clip.marks ?? [:]).sorted { $0.value < $1.value }
                for (name, _) in marks {
                    guard let at = playback.time(of: name) else { continue }
                    try await Task.sleep(for: .seconds(max(0, at.timeIntervalSinceNow)))
                    handler(name)
                }
            }
        }
        defer { markTask?.cancel() }

        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                node.scheduleBuffer(buffer, at: nil, options: [], completionCallbackType: .dataPlayedBack) { _ in
                    continuation.resume()
                }
                node.play(at: startTime)
            }
        } onCancel: {
            node.stop()
        }
        try Task.checkCancellation()
        return playback
    }

    // MARK: Helpers

    private func ensureRunning() {
        if !engine.isRunning { activate() }
    }

    /// Reads the clip's slice of its file into a stereo buffer in the engine's format.
    private func buffer(for clip: VoiceClip) -> AVAudioPCMBuffer? {
        if let cached = cachedBuffers[clip.id] { return cached }

        let name = (clip.file as NSString).deletingPathExtension
        let ext = (clip.file as NSString).pathExtension
        guard let url = Bundle.main.url(forResource: name, withExtension: ext),
              let file = try? AVAudioFile(forReading: url)
        else { return nil }

        let source = file.processingFormat
        guard source.sampleRate == format.sampleRate, (1...2).contains(source.channelCount) else {
            print("AudioGuide: \(clip.file) must be 44.1 kHz mono or stereo")
            return nil
        }

        let rate = source.sampleRate
        let startFrame = min(file.length, AVAudioFramePosition(clip.startTime * rate))
        let endFrame = min(file.length, clip.end.map { AVAudioFramePosition($0 * rate) } ?? file.length)
        let frameCount = AVAudioFrameCount(max(0, endFrame - startFrame))
        guard frameCount > 0,
              let input = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: frameCount),
              let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)
        else { return nil }

        do {
            file.framePosition = startFrame
            try file.read(into: input, frameCount: frameCount)
        } catch {
            print("AudioGuide: failed to read \(clip.file): \(error)")
            return nil
        }

        // Mono goes to both ears; stereo keeps its channels.
        let frames = Int(input.frameLength)
        output.frameLength = input.frameLength
        for channel in 0..<2 {
            let from = input.floatChannelData![min(channel, Int(source.channelCount) - 1)]
            let to = output.floatChannelData![channel]
            to.update(from: from, count: frames)

            // Fade the cut edges over 10 ms so a splice never clicks.
            let ramp = min(frames / 2, Int(rate * 0.01))
            for i in 0..<ramp {
                let gain = Float(i) / Float(ramp)
                if clip.start != nil { to[i] *= gain }
                if clip.end != nil { to[frames - 1 - i] *= gain }
            }
        }

        if Double(frames) / rate < 5 { cachedBuffers[clip.id] = output }
        return output
    }

    private static func loadClips() -> [String: VoiceClip] {
        struct Manifest: Decodable { let clips: [VoiceClip] }
        guard let url = Bundle.main.url(forResource: "voice_clips", withExtension: "json"),
              let data = try? Data(contentsOf: url)
        else {
            print("AudioGuide: voice_clips.json not found in bundle")
            return [:]
        }
        do {
            let manifest = try JSONDecoder().decode(Manifest.self, from: data)
            return Dictionary(manifest.clips.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        } catch {
            print("AudioGuide: voice_clips.json is invalid: \(error)")
            return [:]
        }
    }
}

/// Speaks a line with the system voice. Only used when a recorded clip is missing.
@MainActor
private final class SpeechFallback: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var continuation: CheckedContinuation<Void, Never>?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func speak(_ text: String) async throws {
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.9
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                self.continuation = continuation
                synthesizer.speak(utterance)
            }
        } onCancel: {
            Task { @MainActor in self.stop() }
        }
        try Task.checkCancellation()
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        finish()
    }

    private func finish() {
        continuation?.resume()
        continuation = nil
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finish() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finish() }
    }
}
