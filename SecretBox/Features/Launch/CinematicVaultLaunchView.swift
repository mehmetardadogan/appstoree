import SwiftUI

/// Pure SwiftUI + Canvas cinematic vault opening sequence (~1.6s, zero external video/network assets).
public struct CinematicVaultLaunchView: View {
    public let themeManager: ThemeManager
    public let l10n: LocalizationManager
    public let onFinished: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var vaultAppearScale: CGFloat = 0.78
    @State private var vaultOpacity: Double = 0.0
    @State private var ringExpansion: CGFloat = 0.35
    @State private var dialRotationDegrees: Double = -90
    @State private var boltRetraction: CGFloat = 0.0
    @State private var logoRevealOpacity: Double = 0.0
    @State private var logoOffset: CGFloat = 14

    public init(
        themeManager: ThemeManager,
        l10n: LocalizationManager,
        onFinished: @escaping () -> Void
    ) {
        self.themeManager = themeManager
        self.l10n = l10n
        self.onFinished = onFinished
    }

    public var body: some View {
        ZStack {
            Color(red: 0.016, green: 0.020, blue: 0.048)
                .ignoresSafeArea()

            // Concentric Electric Purple Light Rings
            ZStack {
                ForEach(0..<3, id: \.self) { index in
                    let diameter = CGFloat(190 + index * 58)
                    Circle()
                        .stroke(
                            AngularGradient(
                                colors: [
                                    themeManager.activeTheme.primaryAccent.opacity(0.75 - Double(index) * 0.2),
                                    themeManager.activeTheme.secondaryGlow.opacity(0.18),
                                    themeManager.activeTheme.primaryAccent.opacity(0.65 - Double(index) * 0.18),
                                    Color.clear
                                ],
                                center: .center
                            ),
                            lineWidth: index == 0 ? 2.4 : 1.3
                        )
                        .frame(width: diameter, height: diameter)
                        .scaleEffect(ringExpansion + CGFloat(index) * 0.04)
                        .blur(radius: index == 2 ? 3 : 0)
                        .opacity(vaultOpacity * (1.0 - Double(index) * 0.22))
                }
            }

            VStack(spacing: 28) {
                // Metallic 3D-Styled Vault Door & Rotating Locking Mechanism rendered via native Canvas
                ZStack {
                    VaultDoorCanvasView(
                        accent: themeManager.activeTheme.primaryAccent,
                        dialDegrees: dialRotationDegrees,
                        boltRetraction: boltRetraction
                    )
                    .frame(width: 176, height: 176)
                    .shadow(color: themeManager.activeTheme.primaryAccent.opacity(0.45), radius: 28, x: 0, y: 0)

                    Image(systemName: boltRetraction > 0.7 ? "lock.open.fill" : "lock.fill")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [.white, Color(red: 0.80, green: 0.84, blue: 0.92)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .shadow(color: themeManager.activeTheme.primaryAccent.opacity(0.8), radius: 10)
                }
                .scaleEffect(vaultAppearScale)
                .opacity(vaultOpacity)

                // SecretBox Brand Reveal
                VStack(spacing: 6) {
                    Text(l10n.text(.appName))
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .tracking(1.6)
                        .foregroundStyle(
                            LinearGradient(
                                colors: [
                                    .white,
                                    Color(red: 0.82, green: 0.85, blue: 0.94)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )

                    Text(l10n.text(.appSubtitle).uppercased())
                        .font(.caption.weight(.semibold))
                        .tracking(2.2)
                        .foregroundStyle(themeManager.activeTheme.primaryAccent)
                }
                .opacity(logoRevealOpacity)
                .offset(y: logoOffset)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(l10n.text(.appName)) — \(l10n.text(.appSubtitle))")
        .task {
            await runLaunchSequence()
        }
    }

    @MainActor
    private func runLaunchSequence() async {
        if reduceMotion {
            withAnimation(.easeOut(duration: 0.28)) {
                vaultAppearScale = 1.0
                vaultOpacity = 1.0
                ringExpansion = 1.0
                dialRotationDegrees = 0
                boltRetraction = 1.0
                logoRevealOpacity = 1.0
                logoOffset = 0
            }
            try? await Task.sleep(for: .milliseconds(550))
            onFinished()
            return
        }

        withAnimation(.spring(response: 0.55, dampingFraction: 0.78)) {
            vaultAppearScale = 1.0
            vaultOpacity = 1.0
            ringExpansion = 1.0
        }

        try? await Task.sleep(for: .milliseconds(260))
        HapticsManager.rigidVaultClick(enabled: themeManager.hapticsEnabled)

        withAnimation(.spring(response: 0.65, dampingFraction: 0.74)) {
            dialRotationDegrees = 60
            boltRetraction = 1.0
        }

        withAnimation(.easeOut(duration: 0.45).delay(0.18)) {
            logoRevealOpacity = 1.0
            logoOffset = 0
        }

        try? await Task.sleep(for: .milliseconds(1150))
        onFinished()
    }
}

/// Reusable metallic circular vault door drawn with SwiftUI `Canvas` (also used as an animated hero emblem on Dashboard).
public struct VaultDoorCanvasView: View {
    public let accent: Color
    public let dialDegrees: Double
    public let boltRetraction: CGFloat

    public init(accent: Color, dialDegrees: Double, boltRetraction: CGFloat) {
        self.accent = accent
        self.dialDegrees = dialDegrees
        self.boltRetraction = boltRetraction
    }

    public var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let outerRadius = min(size.width, size.height) * 0.46

            // Outer Brushed Titanium Bezel
            let outerRect = CGRect(
                x: center.x - outerRadius,
                y: center.y - outerRadius,
                width: outerRadius * 2,
                height: outerRadius * 2
            )
            context.fill(
                Path(ellipseIn: outerRect),
                with: .linearGradient(
                    Gradient(colors: [
                        Color(red: 0.34, green: 0.38, blue: 0.47),
                        Color(red: 0.11, green: 0.14, blue: 0.22),
                        Color(red: 0.24, green: 0.27, blue: 0.36)
                    ]),
                    startPoint: CGPoint(x: outerRect.minX, y: outerRect.minY),
                    endPoint: CGPoint(x: outerRect.maxX, y: outerRect.maxY)
                )
            )

            // Recessed Neon Violet Seam Ring
            let seamRadius = outerRadius * 0.84
            let seamRect = CGRect(
                x: center.x - seamRadius,
                y: center.y - seamRadius,
                width: seamRadius * 2,
                height: seamRadius * 2
            )
            context.stroke(
                Path(ellipseIn: seamRect),
                with: .color(accent.opacity(0.92)),
                lineWidth: 3.2
            )

            // 6 Radial Titanium Locking Bolts
            for idx in 0..<6 {
                let baseAngle = Double(idx) * (.pi / 3.0) + (dialDegrees * .pi / 540.0)
                let innerR = outerRadius * (0.42 + 0.08 * boltRetraction)
                let outerR = outerRadius * (0.80 - 0.10 * boltRetraction)
                let p1 = CGPoint(
                    x: center.x + CGFloat(cos(baseAngle)) * innerR,
                    y: center.y + CGFloat(sin(baseAngle)) * innerR
                )
                let p2 = CGPoint(
                    x: center.x + CGFloat(cos(baseAngle)) * outerR,
                    y: center.y + CGFloat(sin(baseAngle)) * outerR
                )
                var boltPath = Path()
                boltPath.move(to: p1)
                boltPath.addLine(to: p2)
                context.stroke(
                    boltPath,
                    with: .color(Color(red: 0.78, green: 0.82, blue: 0.90)),
                    style: StrokeStyle(lineWidth: 5.5, lineCap: .round)
                )
            }

            // Inner Rotating Dial Plate
            let dialRadius = outerRadius * 0.50
            let dialRect = CGRect(
                x: center.x - dialRadius,
                y: center.y - dialRadius,
                width: dialRadius * 2,
                height: dialRadius * 2
            )
            context.fill(
                Path(ellipseIn: dialRect),
                with: .linearGradient(
                    Gradient(colors: [
                        Color(red: 0.18, green: 0.21, blue: 0.30),
                        Color(red: 0.07, green: 0.09, blue: 0.15)
                    ]),
                    startPoint: CGPoint(x: dialRect.minX, y: dialRect.minY),
                    endPoint: CGPoint(x: dialRect.maxX, y: dialRect.maxY)
                )
            )
            context.stroke(
                Path(ellipseIn: dialRect),
                with: .color(Color.white.opacity(0.25)),
                lineWidth: 1.4
            )

            // Precision Dial Tick Marks
            for tick in 0..<12 {
                let tickAngle = Double(tick) * (.pi / 6.0) + (dialDegrees * .pi / 180.0)
                let r1 = dialRadius * 0.76
                let r2 = dialRadius * 0.90
                var tickPath = Path()
                tickPath.move(to: CGPoint(
                    x: center.x + CGFloat(cos(tickAngle)) * r1,
                    y: center.y + CGFloat(sin(tickAngle)) * r1
                ))
                tickPath.addLine(to: CGPoint(
                    x: center.x + CGFloat(cos(tickAngle)) * r2,
                    y: center.y + CGFloat(sin(tickAngle)) * r2
                ))
                context.stroke(
                    tickPath,
                    with: .color(tick % 3 == 0 ? accent : Color.white.opacity(0.45)),
                    style: StrokeStyle(lineWidth: tick % 3 == 0 ? 2.2 : 1.2, lineCap: .round)
                )
            }
        }
    }
}
