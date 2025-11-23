//
//  ContentView.swift
//  PodScrolling
//
//  Created by Tze Shuen Teo on 23/11/25.
//

import SwiftUI
import CoreMotion
internal import Combine

// MARK: - App Entry Point
@main
struct AirPodsScrollApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .frame(minWidth: 500, minHeight: 600)
        }
    }
}

// MARK: - Motion & Scroll Logic
class HeadphoneMotionManager: ObservableObject {
    private let manager = CMHeadphoneMotionManager()
    
    // UI State
    @Published var currentPitch: Double = 0.0
    @Published var isConnected: Bool = false
    @Published var statusText: String = "Waiting for AirPods..."
    @Published var scrollSpeedIndicator: Double = 0.0 // For visual feedback
    
    // User Configuration
    @Published var deadzone: Double = 5.0          // Degrees of buffer
    @Published var sensitivity: Double = 2.0       // Speed multiplier
    @Published var nonLinearity: Double = 1.5      // 1.0 = Linear, 2.0 = Exponential curve
    @Published var isScrollingEnabled: Bool = false // Safety master switch
    
    // Internal Calibration
    private var pitchOffset: Double = 0.0
    
    // Throttling to prevent event flooding (optional, but good for CPU)
    private var lastScrollTime: TimeInterval = 0
    
    func tare() {
        // Set the current physical pitch as the "0" (Neutral) point
        if let data = manager.deviceMotion {
            pitchOffset = data.attitude.pitch
        }
    }
    
    func startUpdates() {
        guard manager.isDeviceMotionAvailable else {
            statusText = "Motion Unavailable.\nCheck Connection."
            isConnected = false
            return
        }
        
        statusText = "Active"
        isConnected = true
        
        manager.startDeviceMotionUpdates(to: OperationQueue.main) { [weak self] (motion, error) in
            guard let self = self, let data = motion else { return }
            
            // 1. Calculate Pitch (Degrees) relative to Tare
            let rawPitch = data.attitude.pitch
            let adjustedPitchRadians = rawPitch - self.pitchOffset
            let pitchDegrees = adjustedPitchRadians * (180.0 / .pi)
            
            self.currentPitch = pitchDegrees
            
            // 2. Perform Scroll Logic if enabled
            if self.isScrollingEnabled {
                self.processScroll(pitch: pitchDegrees)
            } else {
                self.scrollSpeedIndicator = 0
            }
        }
    }
    
    private func processScroll(pitch: Double) {
        let absPitch = abs(pitch)
        
        // 1. Deadzone Check
        // If the head is within the neutral zone, do nothing
        if absPitch < deadzone {
            self.scrollSpeedIndicator = 0
            return
        }
        
        // 2. Calculate "Active" Angle (how far past the deadzone are we?)
        let activeAngle = absPitch - deadzone
        
        // 3. Apply Response Curve (Linear vs Exponential)
        // Formula: (Angle ^ Power) * Sensitivity
        // We preserve the sign (Look Down = Negative Pitch = Scroll Down)
        let direction: Double = pitch > 0 ? 1 : -1
        
        let scrollDirection = direction
        
        let calculatedSpeed = pow(activeAngle, nonLinearity) * sensitivity
        let finalScrollDelta = Int32(calculatedSpeed * scrollDirection)
        
        self.scrollSpeedIndicator = Double(finalScrollDelta)
        
        // 4. Create and Post System Event
        // We assume standard pixel resolution scrolling
        sendScrollEvent(deltaY: finalScrollDelta)
    }
    
    private func sendScrollEvent(deltaY: Int32) {
        guard deltaY != 0 else { return }
        
        // Create a Quartz Event for a scroll wheel
        // wheel1 is Y axis (vertical)
        guard let event = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .pixel,
            wheelCount: 1,
            wheel1: deltaY,
            wheel2: 0,
            wheel3: 0
        ) else { return }
        
        event.post(tap: .cghidEventTap)
    }
    
    func stopUpdates() {
        manager.stopDeviceMotionUpdates()
        statusText = "Stopped"
        isConnected = false
    }
}

// MARK: - User Interface
struct ContentView: View {
    @StateObject private var motionManager = HeadphoneMotionManager()
    @State private var hasPermission = AXIsProcessTrusted()
    
    var body: some View {
        VStack(spacing: 25) {
            
            // --- Header ---
            HStack {
                Image(systemName: "figure.roll")
                    .font(.largeTitle)
                    .foregroundColor(.blue)
                Text("Head Scroll Assist")
                    .font(.title)
                    .bold()
                Spacer()
                ConnectionBadge(isConnected: motionManager.isConnected)
            }
            .padding(.bottom)
            
            // --- Permission Check ---
            if !hasPermission {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.yellow)
                    Text("Accessibility Permission Required")
                        .font(.headline)
                    Spacer()
                    Button("Check Again") {
                        hasPermission = AXIsProcessTrusted()
                    }
                }
                .padding()
                .background(Color.orange.opacity(0.15))
                .cornerRadius(8)
            }
            
            // --- Main Control Toggle ---
            Toggle(isOn: $motionManager.isScrollingEnabled) {
                VStack(alignment: .leading) {
                    Text("Enable Scrolling")
                        .font(.headline)
                    Text("Toggle off to calibrate or rest")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .toggleStyle(SwitchToggleStyle(tint: .green))
            .padding()
            .background(Color(NSColor.controlBackgroundColor))
            .cornerRadius(12)
            
            Divider()
            
            // --- Live Feedback Visualization ---
            HStack(alignment: .center) {
                // Pitch Value
                VStack {
                    Text("Head Pitch")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text(String(format: "%.1f°", motionManager.currentPitch))
                        .font(.system(size: 32, weight: .bold, design: .monospaced))
                        .foregroundColor(abs(motionManager.currentPitch) < motionManager.deadzone ? .gray : .primary)
                }
                .frame(width: 120)
                
                // Active Scroll Output
                VStack {
                    Text("Scroll Speed")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    GeometryReader { geo in
                        ZStack {
                            Capsule().fill(Color.gray.opacity(0.2))
                            // Zero Line
                            Rectangle().fill(Color.gray).frame(width: 2, height: geo.size.height)
                            
                            // Speed Bar
                            HStack {
                                Spacer()
                                Capsule()
                                    .fill(motionManager.scrollSpeedIndicator > 0 ? Color.blue : Color.orange)
                                    .frame(width: min(CGFloat(abs(motionManager.scrollSpeedIndicator) * 2), geo.size.width/2 - 5))
                                    .offset(x: motionManager.scrollSpeedIndicator > 0 ? 0 : 0) // Visual centering handled by spacers logic effectively
                                Spacer()
                            }
                            // Using a simpler offset approach for the bar
                            Capsule()
                                .fill(motionManager.scrollSpeedIndicator > 0 ? Color.blue : Color.orange)
                                .frame(width: min(abs(CGFloat(motionManager.scrollSpeedIndicator)), geo.size.width/2), height: 10)
                                .offset(x: CGFloat(motionManager.scrollSpeedIndicator) / 2) // Simple approximation for visual feedback
                        }
                    }
                    .frame(height: 20)
                }
            }
            .padding(.vertical)
            
            Divider()
            
            // --- Configuration Sliders ---
            Group {
                SettingSlider(
                    title: "Deadzone (Head Neutral)",
                    value: $motionManager.deadzone,
                    range: 0...20,
                    step: 0.5,
                    icon: "pause.circle",
                    format: "%.1f°"
                )
                
                SettingSlider(
                    title: "Speed (Sensitivity)",
                    value: $motionManager.sensitivity,
                    range: 0.5...10,
                    step: 0.5,
                    icon: "hare",
                    format: "%.1fx"
                )
                
                SettingSlider(
                    title: "Response Curve (Linearity)",
                    value: $motionManager.nonLinearity,
                    range: 1.0...3.0,
                    step: 0.1,
                    icon: "chart.xyaxis.line",
                    format: "%.1f"
                )
                Text(motionManager.nonLinearity == 1.0 ? "Linear" : "Exponential (Smoother start, faster end)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            // --- Action Buttons ---
            HStack {
                Button(action: { motionManager.startUpdates() }) {
                    Label("Connect", systemImage: "airpodsmax")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .disabled(motionManager.isConnected)
                
                Button(action: { motionManager.tare() }) {
                    Label("Tare (Set Neutral)", systemImage: "scope")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .disabled(!motionManager.isConnected)
            }
        }
        .padding(30)
        .onAppear {
            motionManager.startUpdates()
        }
    }
}

// MARK: - UI Components
struct SettingSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let icon: String
    let format: String
    
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Image(systemName: icon).foregroundColor(.blue)
                Text(title).fontWeight(.medium)
                Spacer()
                Text(String(format: format, value))
                    .monospacedDigit()
            }
            Slider(value: $value, in: range, step: step)
        }
    }
}

struct ConnectionBadge: View {
    let isConnected: Bool
    
    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(isConnected ? Color.green : Color.red)
                .frame(width: 8, height: 8)
            Text(isConnected ? "Connected" : "Disconnected")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().strokeBorder(Color.gray.opacity(0.3)))
    }
}
