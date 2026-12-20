//
//  AppModel.swift
//  JailbreakChecker
//
//  UI-framework-free display types shared by both interface layers:
//  the SwiftUI target (iOS 16+) and the UIKit target (iOS 13+).
//  ScanEngine references these, so they must not live in AppTheme.swift
//  (which imports SwiftUI and is compiled only into the SwiftUI target).
//
//  This file is Foundation-only.
//

import Foundation

/// Namespace for types shared across both UI layers.
public enum AppModel {

    /// Accent for the status dot (status row and evidence banner).
    /// UI layers map the case to their own color type (Color / UIColor).
    public enum StatusColorKind {
        case neutral
        case running
        case ok
        case warn
        case elevated
        case bad
    }

    /// Big-button appearance model: Start / Cancel / Check Again.
    public enum ButtonMode {
        case start
        case cancel
        case again
    }
}
