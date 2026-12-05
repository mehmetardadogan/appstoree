import SwiftUI
import UIKit
import Observation

/// Monitors app switcher snapshots, screen recording, AirPlay mirroring, and screenshot notifications
/// using strictly supported public Apple APIs (`UIScreen.isCaptured`, `scenePhase`, and screenshot notification).
@Observable
@MainActor
public final class ScreenSecurityMonitor {
    public private(set) var isScreenCaptured: Bool = false
    public private(set) var isPrivacyCurtainActive: Bool = false
    public private(set) var screenshotDetectedCount: Int = 0
    public var protectDuringScreenCapture: Bool {
        didSet {
            UserDefaults.standard.set(protectDuringScreenCapture, forKey: Self.capturePrefKey)
            evaluateCurtainState()
        }
    }

    private static let capturePrefKey = "sbx.pref.protect_screen_capture"
    private var sceneIsForegroundActive: Bool = true
    private var observers: [NSObjectProtocol] = []

    public init() {
        if UserDefaults.standard.object(forKey: Self.capturePrefKey) == nil {
            self.protectDuringScreenCapture = true
        } else {
            self.protectDuringScreenCapture = UserDefaults.standard.bool(forKey: Self.capturePrefKey)
        }
        self.isScreenCaptured = Self.currentScreenCapturedState()
        setupObservers()
        evaluateCurtainState()
    }

    public func handleScenePhaseChange(_ phase: ScenePhase) {
        sceneIsForegroundActive = (phase == .active)
        isScreenCaptured = Self.currentScreenCapturedState()
        evaluateCurtainState()
    }

    private func setupObservers() {
        let center = NotificationCenter.default
        let captureObs = center.addObserver(
            forName: UIScreen.capturedDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isScreenCaptured = Self.currentScreenCapturedState()
                self.evaluateCurtainState()
                if self.isScreenCaptured {
                    SafeLogger.record(.security, eventCode: "screen_capture_detected")
                }
            }
        }

        let screenshotObs = center.addObserver(
            forName: UIApplication.userDidTakeScreenshotNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.screenshotDetectedCount += 1
                SafeLogger.record(.security, eventCode: "screenshot_notification_received")
            }
        }

        observers = [captureObs, screenshotObs]
    }

    private func evaluateCurtainState() {
        let captureBlocked = protectDuringScreenCapture && isScreenCaptured
        isPrivacyCurtainActive = !sceneIsForegroundActive || captureBlocked
    }

    private static func currentScreenCapturedState() -> Bool {
        let connectedScenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let screen = connectedScenes.first?.screen {
            return screen.isCaptured
        }
        return false
    }
}
