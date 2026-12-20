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
                // The whole interface is dark by design (reference page
                // #04060b); do not inherit the system scheme.
                .preferredColorScheme(.dark)
                .persistentSystemOverlays(.hidden)
        }
    }
}
