//
//  AppTheme.swift
//  JailbreakChecker
//
//  Design tokens ported 1:1 from the reference HTML (Jailbreak Checker
//  page): background, card, log box, button gradients, state colors,
//  radii. Keeping them in one place makes the SwiftUI surfaces and the
//  reference design auditable side by side.
//

import SwiftUI

extension Color {
    /// #RRGGBB initializer used throughout the theme.
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }
}

enum AppTheme {

    // MARK: Backgrounds & surfaces

    /// body background: icon navy #0b1226
    static let pageBackground = Color(hex: 0x0B1226)
    /// .card background: rgba(14,18,28,.55) over the fog canvas
    static let cardSurface = Color(hex: 0x0E1426, alpha: 0.55)
    /// card border: rgba(255,255,255,.09)
    static let cardBorder = Color.white.opacity(0.09)
    /// .logbox background: rgba(0,0,0,.45)
    static let logSurface = Color.black.opacity(0.45)
    /// .logbox border: rgba(255,255,255,.07)
    static let logBorder = Color.white.opacity(0.07)
    /// sheet background: rgba(24,28,38,.94)
    static let sheetSurface = Color(hex: 0x161C32, alpha: 0.94)
    /// divider inside cards: rgba(255,255,255,.07)
    static let divider = Color.white.opacity(0.07)

    // MARK: Text

    static let textPrimary = Color(hex: 0xF2F4F8)     // #f2f4f8
    static let textMuted = Color(hex: 0x8F98A9)       // #8f98a9 (brand p)
    static let textBody = Color(hex: 0x98A2B4)        // hintrow color
    static let textStepIdle = Color(hex: 0x8791A2)    // .slabel idle
    static let textStepDone = Color(hex: 0xB9C1CF)    // .step.done .slabel
    static let textFine = Color(hex: 0x6E7688)        // .fine
    static let textLogTimestamp = Color(hex: 0x767E8F)
    static let textLogMessage = Color(hex: 0xB7BFCE)
    static let textLogVerbose = Color(hex: 0x8F97A8)
    static let textLogOk = Color(hex: 0x5FD07A)
    static let textLogBad = Color(hex: 0xFF6961)

    // MARK: State colors

    static let stateNeutral = Color(hex: 0x8E8E93)    // .dot idle
    static let stateRunning = Color(hex: 0xFF9F0A)    // .dot.run (orange)
    static let stateRunningIcon = Color(hex: 0x4DA3FF) // .step.run icon
    static let stateOk = Color(hex: 0x30D158)         // .dot.ok / switches
    static let stateWarn = Color(hex: 0xFFD60A)       // suspect verdict
    static let stateElevated = Color(hex: 0xFF9F0A)   // elevated verdict
    static let stateBad = Color(hex: 0xFF453A)        // .dot.bad / fail rows

    // MARK: Buttons & progress

    static let buttonGradientTop = Color(hex: 0x3AA0FF)
    static let buttonGradientBottom = Color(hex: 0x0A6BE0)
    static let cancelButtonTop = Color(hex: 0x4A5160)
    static let cancelButtonBottom = Color(hex: 0x2B3140)
    static let progressTrack = Color.white.opacity(0.14)
    static let progressFillTop = Color(hex: 0x0A84FF)
    static let progressFillBottom = Color(hex: 0x5AC8FA)

    // MARK: Geometry

    static let cardRadius: CGFloat = 18
    static let buttonRadius: CGFloat = 16
    static let buttonHeight: CGFloat = 54
    static let groupRadius: CGFloat = 14
    static let appIconSize: CGFloat = 46
    /// Reference page constrains the app column to 430pt.
    static let contentMaxWidth: CGFloat = 430

    // MARK: Button appearance model

    enum ButtonMode {
        case start
        case cancel
        case again
    }

    enum StatusColorKind {
        case neutral
        case running
        case ok
        case warn
        case elevated
        case bad

        var color: Color {
            switch self {
            case .neutral: return stateNeutral
            case .running: return stateRunning
            case .ok: return stateOk
            case .warn: return stateWarn
            case .elevated: return stateElevated
            case .bad: return stateBad
            }
        }
    }
}

/// Press feedback matching the reference page's `:active` style
/// (scale .975).
struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}
