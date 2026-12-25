import CoreMotion
import SwiftUI
import UIKit

/// Drives a subtle device-motion parallax offset for the Now Playing artwork.
/// Updates run only while Now Playing is visible and pause when the app is in the
/// background or the system Reduce Motion setting is enabled.
@MainActor
final class MotionParallaxController: ObservableObject {
    static let shared = MotionParallaxController()

    /// Normalized parallax offset in the range -1...1. Zero is level/neutral.
    @Published private(set) var offset: CGPoint = .zero

    private let motionManager = CMMotionManager()
    private let motionQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "com.khzlite.motion"
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInteractive
        return queue
    }()

    private var isActive = false
    private var baseRoll: Double?
    private var basePitch: Double?
    private var smoothX: Double = 0
    private var smoothY: Double = 0

    private init() {
        let center = NotificationCenter.default
        center.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.suspendUpdates()
            }
        }
        center.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.resumeUpdatesIfNeeded()
            }
        }
    }

    func setActive(_ active: Bool) {
        if active {
            start()
        } else {
            stop()
        }
    }

    private func start() {
        isActive = true
        startUpdatesIfNeeded()
    }

    private func startUpdatesIfNeeded() {
        guard isActive else { return }
        guard !UIAccessibility.isReduceMotionEnabled else {
            resetOffset()
            return
        }
        guard motionManager.isDeviceMotionAvailable,
              UIApplication.shared.applicationState == .active,
              !motionManager.isDeviceMotionActive else { return }

        resetOffset()
        baseRoll = nil
        basePitch = nil
        motionManager.deviceMotionUpdateInterval = 1.0 / 45.0
        motionManager.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: motionQueue) { [weak self] motion, _ in
            guard let motion else { return }
            let roll = motion.attitude.roll
            let pitch = motion.attitude.pitch
            Task { @MainActor [weak self] in
                self?.process(roll: roll, pitch: pitch)
            }
        }
    }

    private func process(roll: Double, pitch: Double) {
        guard isActive else { return }
        guard !UIAccessibility.isReduceMotionEnabled else {
            resetOffset()
            return
        }

        if baseRoll == nil {
            baseRoll = roll
            basePitch = pitch
            return
        }

        let rawX = (roll - (baseRoll ?? roll)) / 0.38
        let rawY = (pitch - (basePitch ?? pitch)) / 0.38
        let targetX = max(-1, min(1, rawX))
        let targetY = max(-1, min(1, rawY))

        smoothX += (targetX - smoothX) * 0.16
        smoothY += (targetY - smoothY) * 0.16

        // Move opposite the tilt so the artwork reads as sitting behind the page.
        let next = CGPoint(x: -smoothX, y: -smoothY)
        if abs(next.x - offset.x) > 0.001 || abs(next.y - offset.y) > 0.001 {
            offset = next
        }
    }

    private func suspendUpdates() {
        guard motionManager.isDeviceMotionActive else { return }
        motionManager.stopDeviceMotionUpdates()
    }

    private func resumeUpdatesIfNeeded() {
        guard isActive, !motionManager.isDeviceMotionActive else { return }
        startUpdatesIfNeeded()
    }

    private func stop() {
        isActive = false
        motionManager.stopDeviceMotionUpdates()
        baseRoll = nil
        basePitch = nil
        resetOffset()
    }

    private func resetOffset() {
        smoothX = 0
        smoothY = 0
        if offset != .zero {
            offset = .zero
        }
    }
}
