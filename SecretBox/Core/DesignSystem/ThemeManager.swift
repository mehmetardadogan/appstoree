import SwiftUI
import Observation

public enum AppearancePreference: String, CaseIterable, Identifiable, Sendable {
    case dark
    case light
    case system

    public var id: String { rawValue }

    public var colorScheme: ColorScheme? {
        switch self {
        case .dark: return .dark
        case .light: return .light
        case .system: return nil
        }
    }

    public func localizedLabel(isTurkish: Bool) -> String {
        switch self {
        case .dark: return isTurkish ? "Koyu (Obsidyen)" : "Dark (Obsidian)"
        case .light: return isTurkish ? "Açık (Platin)" : "Light (Platinum)"
        case .system: return isTurkish ? "Sistem" : "System"
        }
    }
}

public enum VaultAccentTheme: String, CaseIterable, Identifiable, Sendable {
    case obsidianViolet
    case cyberCobalt
    case titaniumEmerald
    case royalAmethystGold

    public var id: String { rawValue }

    public var requiresPremium: Bool {
        self != .obsidianViolet
    }

    public func title(isTurkish: Bool) -> String {
        switch self {
        case .obsidianViolet: return isTurkish ? "Obsidyen Elektrik Moru" : "Obsidian Electric Violet"
        case .cyberCobalt: return isTurkish ? "Siber Gece Kobaltı" : "Cyber Midnight Cobalt"
        case .titaniumEmerald: return isTurkish ? "Titanyum Zümrüt" : "Titanium Emerald"
        case .royalAmethystGold: return isTurkish ? "Ametist & Metalik Altın" : "Amethyst & Brushed Gold"
        }
    }

    public var primaryAccent: Color {
        switch self {
        case .obsidianViolet: return Color(red: 0.545, green: 0.361, blue: 0.965) // #8B5CF6
        case .cyberCobalt: return Color(red: 0.231, green: 0.510, blue: 0.965)    // #3B82F6
        case .titaniumEmerald: return Color(red: 0.063, green: 0.725, blue: 0.506)// #10B981
        case .royalAmethystGold: return Color(red: 0.851, green: 0.655, blue: 0.247) // #D9A73F
        }
    }

    public var secondaryGlow: Color {
        switch self {
        case .obsidianViolet: return Color(red: 0.659, green: 0.333, blue: 0.969) // #A855F7
        case .cyberCobalt: return Color(red: 0.388, green: 0.400, blue: 0.945)    // #6366F1
        case .titaniumEmerald: return Color(red: 0.078, green: 0.722, blue: 0.651)// #14B8A6
        case .royalAmethystGold: return Color(red: 0.545, green: 0.361, blue: 0.965)
        }
    }

    public var metallicSilver: Color {
        Color(red: 0.82, green: 0.85, blue: 0.91)
    }
}

@Observable
@MainActor
public final class ThemeManager {
    private static let themeKey = "sbx.pref.accent_theme"
    private static let appearanceKey = "sbx.pref.appearance_mode"
    private static let hapticsKey = "sbx.pref.haptics_enabled"

    public var activeTheme: VaultAccentTheme {
        didSet {
            UserDefaults.standard.set(activeTheme.rawValue, forKey: Self.themeKey)
        }
    }

    public var appearance: AppearancePreference {
        didSet {
            UserDefaults.standard.set(appearance.rawValue, forKey: Self.appearanceKey)
        }
    }

    public var hapticsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(hapticsEnabled, forKey: Self.hapticsKey)
        }
    }

    public init() {
        let rawTheme = UserDefaults.standard.string(forKey: Self.themeKey) ?? VaultAccentTheme.obsidianViolet.rawValue
        self.activeTheme = VaultAccentTheme(rawValue: rawTheme) ?? .obsidianViolet

        let rawApp = UserDefaults.standard.string(forKey: Self.appearanceKey) ?? AppearancePreference.dark.rawValue
        self.appearance = AppearancePreference(rawValue: rawApp) ?? .dark

        if UserDefaults.standard.object(forKey: Self.hapticsKey) == nil {
            self.hapticsEnabled = true
        } else {
            self.hapticsEnabled = UserDefaults.standard.bool(forKey: Self.hapticsKey)
        }
    }

    public func backgroundTop(for scheme: ColorScheme) -> Color {
        if scheme == .light {
            return Color(red: 0.95, green: 0.96, blue: 0.99)
        }
        return Color(red: 0.024, green: 0.031, blue: 0.071) // Deep Obsidian #060812
    }

    public func backgroundBottom(for scheme: ColorScheme) -> Color {
        if scheme == .light {
            return Color(red: 0.89, green: 0.91, blue: 0.96)
        }
        return Color(red: 0.047, green: 0.071, blue: 0.149) // Midnight Navy #0C1226
    }

    public func primaryText(for scheme: ColorScheme) -> Color {
        scheme == .light ? Color(red: 0.07, green: 0.09, blue: 0.16) : Color(red: 0.96, green: 0.97, blue: 0.99)
    }

    public func secondaryText(for scheme: ColorScheme) -> Color {
        scheme == .light ? Color(red: 0.35, green: 0.39, blue: 0.49) : Color(red: 0.64, green: 0.69, blue: 0.79)
    }
}

extension Color {
    public init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (139, 92, 246)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: 1.0
        )
    }
}
