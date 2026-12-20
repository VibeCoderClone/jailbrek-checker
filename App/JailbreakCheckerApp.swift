//
//  JailbreakCheckerApp.swift
//  JailbreakChecker
//
//  App entry point. Single-screen SwiftUI app; no navigation stack is
//  needed (main view + two sheets).
//

import SwiftUI

@main
struct JailbreakCheckerApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                // The whole interface is dark by design (theme background
                // #0b1226; do not inherit the system scheme.
                .preferredColorScheme(.dark)
                .persistentSystemOverlays(.hidden)
        }
    }
}
