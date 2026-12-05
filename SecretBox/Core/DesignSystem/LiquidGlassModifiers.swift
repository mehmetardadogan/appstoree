import SwiftUI
import UIKit
import Observation

// MARK: - Haptic Feedback Engine

@MainActor
public enum HapticsManager {
    public static func lightTap(enabled: Bool = true) {
        guard enabled else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    public static func mediumImpact(enabled: Bool = true) {
        guard enabled else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    public static func rigidVaultClick(enabled: Bool = true) {
        guard enabled else { return }
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
    }

    public static func notify(_ type: UINotificationFeedbackGenerator.FeedbackType, enabled: Bool = true) {
        guard enabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(type)
    }

    public static func selectionChanged(enabled: Bool = true) {
        guard enabled else { return }
        UISelectionFeedbackGenerator().selectionChanged()
    }
}

// MARK: - Adaptive iOS 26 Liquid Glass + iOS 17/18 Specular Glass Modifier

public struct SecretBoxGlassCardModifier: ViewModifier {
    public let cornerRadius: CGFloat
    public let accentColor: Color
    public let prominence: Double

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    public func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if reduceTransparency {
            content
                .background(
                    shape.fill(
                        colorScheme == .dark
                            ? Color(red: 0.09, green: 0.12, blue: 0.21)
                            : Color(red: 0.94, green: 0.95, blue: 0.98)
                    )
                )
                .overlay(shape.strokeBorder(accentColor.opacity(0.35), lineWidth: 1))
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                content
                    .glassEffect(.regular, in: shape)
                    .overlay(
                        shape.strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(colorScheme == .dark ? 0.26 : 0.65),
                                    accentColor.opacity(0.32 * prominence),
                                    Color.white.opacity(0.05)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.9
                        )
                    )
                    .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.36 : 0.08), radius: 16, x: 0, y: 8)
            } else {
                fallbackGlassSurface(content: content, shape: shape)
            }
            #else
            fallbackGlassSurface(content: content, shape: shape)
            #endif
        }
    }

    @ViewBuilder
    private func fallbackGlassSurface(content: Content, shape: RoundedRectangle) -> some View {
        content
            .background(.ultraThinMaterial, in: shape)
            .background(
                shape.fill(
                    LinearGradient(
                        colors: [
                            accentColor.opacity(colorScheme == .dark ? 0.09 * prominence : 0.05 * prominence),
                            Color.clear
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            )
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(colorScheme == .dark ? 0.28 : 0.72),
                            accentColor.opacity(0.35 * prominence),
                            Color.white.opacity(0.04)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
            )
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.42 : 0.10), radius: 18, x: 0, y: 10)
    }
}

extension View {
    public func secretBoxGlassCard(
        cornerRadius: CGFloat = 22,
        accent: Color = Color(red: 0.545, green: 0.361, blue: 0.965),
        prominence: Double = 1.0
    ) -> some View {
        modifier(
            SecretBoxGlassCardModifier(
                cornerRadius: cornerRadius,
                accentColor: accent,
                prominence: prominence
            )
        )
    }
}

// MARK: - Battery-Conscious Animated Aurora Mesh Background

public struct AnimatedAuroraBackground: View {
    public let themeManager: ThemeManager

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(themeManager: ThemeManager) {
        self.themeManager = themeManager
    }

    public var body: some View {
        let isAnimated = !reduceMotion && scenePhase == .active
        ZStack {
            LinearGradient(
                colors: [
                    themeManager.backgroundTop(for: colorScheme),
                    themeManager.backgroundBottom(for: colorScheme)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            if isAnimated {
                TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: !isAnimated)) { timeline in
                    let t = timeline.date.timeIntervalSinceReferenceDate
                    auroraCanvas(phase: t)
                }
            } else {
                auroraCanvas(phase: 1.2)
            }
        }
        .ignoresSafeArea()
    }

    private func auroraCanvas(phase: Double) -> some View {
        Canvas { context, size in
            let accent = themeManager.activeTheme.primaryAccent
            let glow = themeManager.activeTheme.secondaryGlow
            let opacityScale: Double = (colorScheme == .dark) ? 0.24 : 0.13

            let orb1Center = CGPoint(
                x: size.width * (0.22 + 0.14 * sin(phase * 0.28)),
                y: size.height * (0.18 + 0.10 * cos(phase * 0.22))
            )
            let orb2Center = CGPoint(
                x: size.width * (0.80 + 0.12 * cos(phase * 0.19)),
                y: size.height * (0.72 + 0.12 * sin(phase * 0.25))
            )

            let radius1 = max(size.width, size.height) * 0.55
            let radius2 = max(size.width, size.height) * 0.50

            context.fill(
                Path(ellipseIn: CGRect(
                    x: orb1Center.x - radius1,
                    y: orb1Center.y - radius1,
                    width: radius1 * 2,
                    height: radius1 * 2
                )),
                with: .radialGradient(
                    Gradient(colors: [accent.opacity(opacityScale), .clear]),
                    center: orb1Center,
                    startRadius: 8,
                    endRadius: radius1
                )
            )

            context.fill(
                Path(ellipseIn: CGRect(
                    x: orb2Center.x - radius2,
                    y: orb2Center.y - radius2,
                    width: radius2 * 2,
                    height: radius2 * 2
                )),
                with: .radialGradient(
                    Gradient(colors: [glow.opacity(opacityScale * 0.85), .clear]),
                    center: orb2Center,
                    startRadius: 8,
                    endRadius: radius2
                )
            )
        }
    }
}

// MARK: - Animated Toast Notification Banner

public enum ToastKind: Sendable, Equatable {
    case success
    case warning
    case error
}

public struct ToastMessage: Identifiable, Sendable, Equatable {
    public let id = UUID()
    public let kind: ToastKind
    public let text: String
}

@Observable
@MainActor
public final class ToastBannerCenter {
    public private(set) var currentToast: ToastMessage?
    private var dismissTask: Task<Void, Never>?

    public init() {}

    public func show(_ text: String, kind: ToastKind = .success, hapticsEnabled: Bool = true) {
        dismissTask?.cancel()
        switch kind {
        case .success: HapticsManager.notify(.success, enabled: hapticsEnabled)
        case .warning: HapticsManager.notify(.warning, enabled: hapticsEnabled)
        case .error: HapticsManager.notify(.error, enabled: hapticsEnabled)
        }
        withAnimation(.spring(response: 0.36, dampingFraction: 0.8)) {
            currentToast = ToastMessage(kind: kind, text: text)
        }
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3.2))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.25)) {
                    self?.currentToast = nil
                }
            }
        }
    }
}

public struct ToastOverlayView: View {
    public let toast: ToastMessage
    public let accent: Color

    public var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbolName)
                .font(.headline.weight(.semibold))
                .foregroundStyle(iconColor)

            Text(toast.text)
                .font(.subheadline.weight(.medium))
                .multilineTextAlignment(.leading)
                .lineLimit(3)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .secretBoxGlassCard(cornerRadius: 18, accent: iconColor, prominence: 1.2)
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .accessibilityElement(children: .combine)
    }

    private var symbolName: String {
        switch toast.kind {
        case .success: return "checkmark.shield.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        }
    }

    private var iconColor: Color {
        switch toast.kind {
        case .success: return Color(red: 0.16, green: 0.84, blue: 0.55)
        case .warning: return Color(red: 0.96, green: 0.68, blue: 0.20)
        case .error: return Color(red: 0.96, green: 0.31, blue: 0.38)
        }
    }
}

// MARK: - Bespoke Floating Glass Bottom Navigation Bar

public enum VaultMainTab: String, CaseIterable, Identifiable, Sendable {
    case dashboard
    case photos
    case videos
    case documents
    case notes

    public var id: String { rawValue }

    public var symbolName: String {
        switch self {
        case .dashboard: return "lock.shield.fill"
        case .photos: return "photo.on.rectangle.angled"
        case .videos: return "film.stack.fill"
        case .documents: return "doc.viewfinder.fill"
        case .notes: return "note.text"
        }
    }

    @MainActor
    public func title(using l10n: LocalizationManager) -> String {
        switch self {
        case .dashboard: return l10n.text(.tabDashboard)
        case .photos: return l10n.text(.tabPhotos)
        case .videos: return l10n.text(.tabVideos)
        case .documents: return l10n.text(.tabFiles)
        case .notes: return l10n.text(.tabNotes)
        }
    }
}

public struct CustomFloatingTabBar: View {
    @Binding public var selectedTab: VaultMainTab
    public let l10n: LocalizationManager
    public let themeManager: ThemeManager
    @Namespace private var pillNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public var body: some View {
        HStack(spacing: 4) {
            ForEach(VaultMainTab.allCases) { tab in
                let isSelected = (selectedTab == tab)
                Button {
                    HapticsManager.selectionChanged(enabled: themeManager.hapticsEnabled)
                    if reduceMotion {
                        selectedTab = tab
                    } else {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                            selectedTab = tab
                        }
                    }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: tab.symbolName)
                            .font(.system(size: 18, weight: isSelected ? .bold : .medium))
                            .symbolEffect(.bounce, value: isSelected)
                        Text(tab.title(using: l10n))
                            .font(.caption2.weight(isSelected ? .semibold : .regular))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .foregroundStyle(
                        isSelected
                            ? Color.white
                            : Color.secondary
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background {
                        if isSelected {
                            Capsule(style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            themeManager.activeTheme.primaryAccent,
                                            themeManager.activeTheme.secondaryGlow
                                        ],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .matchedGeometryEffect(id: "activeTabPill", in: pillNamespace)
                                .shadow(color: themeManager.activeTheme.primaryAccent.opacity(0.45), radius: 10, x: 0, y: 4)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title(using: l10n))
                .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : [.isButton])
            }
        }
        .padding(7)
        .secretBoxGlassCard(cornerRadius: 32, accent: themeManager.activeTheme.primaryAccent, prominence: 1.1)
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
    }
}
