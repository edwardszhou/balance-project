//
//  SessionViewModel.swift
//  BalanceProject
//

import Foundation
import CoreMotion
import Observation
import SwiftUI
import simd

@Observable
@MainActor
class SessionViewModel {
    @ObservationIgnored @AppStorage("userName") private var userName = ""
    
    var currentSession: MotionSession?
    
    /// Rolling live data for the recording UI. Not observed; views poll it.
    @ObservationIgnored let airpodsLive = LiveMotionState()
    @ObservationIgnored let phoneLive = LiveMotionState()
    
    var isRecording: Bool = false
    
    private let uploadService = SessionUploadService()
    
    private let airpodsMotion = AirpodsMotionService()
    private let phoneMotion = PhoneMotionService()
    #if targetEnvironment(simulator)
    private let simulatedFeed = SimulatedMotionFeed()
    #endif
    
    init() {
        airpodsMotion.onUpdate = { [weak self] data, timing in
            guard let self, self.isRecording else { return }
            
            let datapoint = MotionDatapoint(data, timing: timing, source: .airpods)
            let orientation = Self.quaternion(data)
            
            Task{ @MainActor in
                self.currentSession?.addDatapoint(datapoint)
                Self.feed(self.airpodsLive, datapoint: datapoint, orientation: orientation)
            }
        }
        
        phoneMotion.onUpdate = { [weak self] data, timing in
            guard let self, self.isRecording else { return }
            
            let datapoint = MotionDatapoint(data, timing: timing, source: .phone)
            let orientation = Self.quaternion(data)
            
            Task{ @MainActor in
                self.currentSession?.addDatapoint(datapoint)
                Self.feed(self.phoneLive, datapoint: datapoint, orientation: orientation)
            }
        }
    }
    
    func startSession() {
        guard !isRecording else { return }
        
        currentSession = MotionSession(userName: userName)
        airpodsLive.reset()
        phoneLive.reset()
        airpodsMotion.startTracking()
        phoneMotion.startTracking()
        #if targetEnvironment(simulator)
        simulatedFeed.start(airpods: airpodsLive, phone: phoneLive)
        #endif

        isRecording = true
    }
    func endSession() -> MotionSession? {
        guard isRecording, let session = currentSession else { return nil }
        
        airpodsMotion.stopTracking()
        phoneMotion.stopTracking()
        #if targetEnvironment(simulator)
        simulatedFeed.stop()
        #endif
        session.end()
        
        currentSession = nil
        isRecording = false
        
        return session
    }
    
    func uploadSession(_ session: MotionSession) {
        Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            do {
                try await self.uploadService.uploadJSON(session)
                await MainActor.run {
                    session.isUploaded = true
                }
            } catch {
                print("Failed to upload session: \(error)")
            }
        }
    }

    nonisolated private static func quaternion(_ motion: CMDeviceMotion) -> simd_quatf {
        let q = motion.attitude.quaternion
        return simd_quatf(ix: Float(q.x), iy: Float(q.y), iz: Float(q.z), r: Float(q.w))
    }

    private static func feed(_ live: LiveMotionState, datapoint: MotionDatapoint, orientation: simd_quatf) {
        live.append(
            timestamp: datapoint.timing.timestamp,
            orientation: orientation,
            angles: EulerAngles(pitch: datapoint.anglePitch, roll: datapoint.angleRoll, yaw: datapoint.angleYaw),
            acceleration: [datapoint.accelerationX, datapoint.accelerationY, datapoint.accelerationZ],
            sampleRateHz: datapoint.timing.sampleRateHz
        )
    }
}
