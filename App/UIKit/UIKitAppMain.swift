//
//  UIKitAppMain.swift
//  JailbreakCheckerUIKit
//
//  Entry point for the legacy UIKit target. This target exists for
//  older devices that cannot run the SwiftUI interface (which requires
//  iOS 16 features); it renders the identical design with plain UIKit
//  and shares every detection component with the SwiftUI target:
//  Core/, ScanEngine, AppModel, and LiveDeviceEnvironment.
//
//  The deployment target is iOS 13.0 — that is the floor for Swift
//  Concurrency (back-deployed `_Concurrency` runtime), which the scan
//  engine's async probe pipeline requires. iOS 13 is also the first
//  release with an app-window/dark-mode UI that matches the design.
//
//  Classic (non-scene) UIApplicationDelegate lifecycle, mirroring what
//  SwiftUI's WindowGroup does: one window, one root view controller,
//  two modally presented sheets, forced dark appearance.
//

import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {

    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = RootViewController()
        // The whole interface is dark by design (theme background
        // #0b1226); do not inherit the system scheme.
        window.overrideUserInterfaceStyle = .dark
        window.makeKeyAndVisible()
        self.window = window
        return true
    }
}
