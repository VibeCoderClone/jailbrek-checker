//
//  UIKitTheme.swift
//  JailbreakCheckerUIKit
//
//  UIKit mirror of AppTheme.swift: the same design tokens ported 1:1
//  from the reference HTML, expressed with UIColor so the legacy
//  target renders the identical design without SwiftUI.
//
//  Values here MUST stay in sync with AppTheme.swift (SwiftUI target) —
//  both were ported from the same reference page. Keeping them in one
//  place per target makes the two interfaces auditable side by side.
//

import UIKit

extension UIColor {
    /// #RRGGBB initializer used throughout the legacy theme.
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255.0,
                  green: CGFloat((hex >> 8) & 0xFF) / 255.0,
                  blue: CGFloat(hex & 0xFF) / 255.0,
                  alpha: alpha)
    }
}

enum UIKitTheme {

    // MARK: Backgrounds & surfaces

    /// body background: icon navy #0b1226
    static let pageBackground = UIColor(hex: 0x0B1226)
    /// .card background: rgba(14,18,28,.55) over the fog canvas
    static let cardSurface = UIColor(hex: 0x0E1426, alpha: 0.55)
    /// card border: rgba(255,255,255,.09)
    static let cardBorder = UIColor.white.withAlphaComponent(0.09)
    /// .logbox background: rgba(0,0,0,.45)
    static let logSurface = UIColor.black.withAlphaComponent(0.45)
    /// .logbox border: rgba(255,255,255,.07)
    static let logBorder = UIColor.white.withAlphaComponent(0.07)
    /// sheet background: rgba(24,28,38,.94)
    static let sheetSurface = UIColor(hex: 0x161C32, alpha: 0.94)
    /// divider inside cards: rgba(255,255,255,.07)
    static let divider = UIColor.white.withAlphaComponent(0.07)

    // MARK: Text

    static let textPrimary = UIColor(hex: 0xF2F4F8)     // #f2f4f8
    static let textMuted = UIColor(hex: 0x8F98A9)       // #8f98a9 (brand p)
    static let textBody = UIColor(hex: 0x98A2B4)        // hintrow color
    static let textStepIdle = UIColor(hex: 0x8791A2)    // .slabel idle
    static let textStepDone = UIColor(hex: 0xB9C1CF)    // .step.done .slabel
    static let textFine = UIColor(hex: 0x6E7688)        // .fine
    static let textLogTimestamp = UIColor(hex: 0x767E8F)
    static let textLogMessage = UIColor(hex: 0xB7BFCE)
    static let textLogVerbose = UIColor(hex: 0x8F97A8)
    static let textLogOk = UIColor(hex: 0x5FD07A)
    static let textLogBad = UIColor(hex: 0xFF6961)

    // MARK: State colors

    static let stateNeutral = UIColor(hex: 0x8E8E93)    // .dot idle
    static let stateRunning = UIColor(hex: 0xFF9F0A)    // .dot.run (orange)
    static let stateRunningIcon = UIColor(hex: 0x4DA3FF) // .step.run icon
    static let stateOk = UIColor(hex: 0x30D158)         // .dot.ok / switches
    static let stateWarn = UIColor(hex: 0xFFD60A)       // suspect verdict
    static let stateElevated = UIColor(hex: 0xFF9F0A)   // elevated verdict
    static let stateBad = UIColor(hex: 0xFF453A)        // .dot.bad / fail rows

    // MARK: Buttons & progress

    static let buttonGradientTop = UIColor(hex: 0x3AA0FF)
    static let buttonGradientBottom = UIColor(hex: 0x0A6BE0)
    static let cancelButtonTop = UIColor(hex: 0x4A5160)
    static let cancelButtonBottom = UIColor(hex: 0x2B3140)
    static let progressTrack = UIColor.white.withAlphaComponent(0.14)
    static let progressFillTop = UIColor(hex: 0x0A84FF)
    static let progressFillBottom = UIColor(hex: 0x5AC8FA)

    // MARK: Accent (title colors not in AppTheme)

    static let accent = UIColor(hex: 0x0A84FF)          // Done button
    static let stepFail = UIColor(hex: 0xFF8A80)        // .step.fail label
    static let stepIdleIcon = UIColor(hex: 0x7A8394)    // unavailable ring / icon
    static let hintIcon = UIColor(hex: 0x6E7A8C)        // hint shield icon
    static let iconLight = UIColor(hex: 0xE9EDF5)       // top-bar icon glyph
    static let gearIcon = UIColor(hex: 0xC6CCDA)        // gear button glyph
    static let progressCaption = UIColor(hex: 0x8E96A6) // progress labels
    static let toggleSubtitle = UIColor(hex: 0x8A92A2)  // toggle rows
    static let chipSurface = UIColor.white.withAlphaComponent(0.04)

    // MARK: Geometry

    static let cardRadius: CGFloat = 18
    // Start Scan button: larger height and rounder corners by request
    // (2025-12). Values here MUST stay in sync with AppTheme.swift.
    static let buttonRadius: CGFloat = 28
    static let buttonHeight: CGFloat = 62
    static let groupRadius: CGFloat = 14
    /// Reference page constrains the app column to 430pt.
    static let contentMaxWidth: CGFloat = 430
    /// Log box cap (reference `.logbox` max-height).
    static let logBoxMaxHeight: CGFloat = 132

    // MARK: SF Symbols

    /// SF Symbols did not ship every symbol name in iOS 13; try the
    /// preferred name first and fall back to an older synonym so the
    /// interface degrades gracefully instead of losing an icon.
    static func symbolImage(_ names: [String],
                            pointSize: CGFloat,
                            weight: UIImage.SymbolWeight = .regular) -> UIImage? {
        let config = UIImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
        for name in names {
            if let image = UIImage(systemName: name)?.applyingSymbolConfiguration(config) {
                return image
            }
        }
        return nil
    }

    /// Tinted symbol with the same fallback chain.
    static func symbolImage(_ names: [String],
                            pointSize: CGFloat,
                            weight: UIImage.SymbolWeight = .regular,
                            tint: UIColor) -> UIImage? {
        guard let image = symbolImage(names, pointSize: pointSize, weight: weight) else {
            return nil
        }
        return image.withTintColor(tint, renderingMode: .alwaysOriginal)
    }
}

// MARK: - Status color mapping

extension AppModel.StatusColorKind {
    /// UIKit color for the status dot accent (mirror of the SwiftUI
    /// `color` extension in AppTheme.swift).
    var uiColor: UIColor {
        switch self {
        case .neutral: return UIKitTheme.stateNeutral
        case .running: return UIKitTheme.stateRunning
        case .ok: return UIKitTheme.stateOk
        case .warn: return UIKitTheme.stateWarn
        case .elevated: return UIKitTheme.stateElevated
        case .bad: return UIKitTheme.stateBad
        }
    }
}

// MARK: - Log level color mapping

extension LogLevel {
    /// Color for a log box message (mirror of LogBoxView.color(for:)).
    var uiColor: UIColor {
        switch self {
        case .info: return UIKitTheme.textLogMessage
        case .verbose: return UIKitTheme.textLogVerbose
        case .ok: return UIKitTheme.textLogOk
        case .bad: return UIKitTheme.textLogBad
        }
    }
}
