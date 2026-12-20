//
//  MockDeviceEnvironment.swift
//  JailbreakCheckerTests
//
//  Canned DeviceEnvironment for unit tests. Lets the probe logic run
//  both in Xcode's unit test target and on the Linux verification
//  package (see Tools/verify-linux and README's verification section).
//

import Foundation
#if canImport(CredenceCore)
@testable import CredenceCore
#else
@testable import JailbreakChecker
#endif

final class MockDeviceEnvironment: DeviceEnvironment {

    var isSimulator = false
    var appBundlePath = "/private/var/containers/Bundle/Application/AAAA/App.app"

    var files: Set<String> = []
    var directories: Set<String> = []
    var unreadableDirectories: Set<String> = []
    var executables: Set<String> = []
    var symlinks: Set<String> = []
    var environment: [String: String] = [:]
    var sysctls: [String: String] = [:]
    var openableSchemes: Set<String> = []
    var images: [String] = []
    var symbols: Set<String> = []
    var prologues: [String: [UInt32]] = [:]
    /// PF-8: task-level exception masks with a registered handler.
    /// `[]` = stock profile; `nil` = Mach call failed (unknown).
    var exceptionPortMasks: [UInt32]? = []
    var rootWritable: Bool? = false
    var embeddedProfile = false
    var attestSupported: Bool? = false

    func fileExists(_ path: String) -> Bool {
        files.contains(path) || directories.contains(path)
    }

    func isDirectory(_ path: String) -> Bool {
        directories.contains(path)
    }

    func directoryContents(_ path: String) -> [String]? {
        if unreadableDirectories.contains(path) { return nil }
        guard directories.contains(path) else { return nil }
        return contents[path] ?? []
    }

    var contents: [String: [String]] = [:]

    func isExecutableFile(_ path: String) -> Bool {
        executables.contains(path)
    }

    func isSymlink(_ path: String) -> Bool {
        symlinks.contains(path)
    }

    func environmentValue(forKey key: String) -> String? {
        environment[key]
    }

    func sysctlString(_ name: String) -> String? {
        sysctls[name]
    }

    func canOpenURLScheme(_ scheme: String) async -> Bool {
        openableSchemes.contains(scheme)
    }

    func loadedImagePaths() -> [String] {
        images
    }

    func resolveSymbol(_ name: String) -> Bool {
        symbols.contains(name)
    }

    func symbolPrologueWords(_ name: String, wordCount: Int) -> [UInt32]? {
        guard let words = prologues[name], words.count >= wordCount else {
            return nil
        }
        return Array(words.prefix(wordCount))
    }

    func taskExceptionPortMasks() -> [UInt32]? {
        exceptionPortMasks
    }

    func rootFilesystemIsWritable() -> Bool? {
        rootWritable
    }

    var embeddedMobileProvisionPresent: Bool { embeddedProfile }

    var appAttestSupported: Bool? { attestSupported }
}

// MARK: - Shared fixtures

enum Fixtures {
    /// A "stock device" environment: nothing present, everything false.
    /// The app bundle itself is the one directory that must exist (the
    /// AppIntegrityModule's bundle sanity check stats it).
    static func stockDevice() -> MockDeviceEnvironment {
        let env = MockDeviceEnvironment()
        env.directories = [env.appBundlePath]
        env.sysctls = [
            "hw.machine": "iPhone15,3",
            "kern.osversion": "22H18",
            "kern.osrelease": "22.6.0",
        ]
        return env
    }

    /// A rootless jailbreak (Dopamine-class): validated /var/jb tree,
    /// JB_ROOT_PATH marker, injected ElleKit image, Sileo+Zebra handlers.
    static func rootlessJailbroken() -> MockDeviceEnvironment {
        let env = stockDevice()
        env.directories = [
            "/var/jb", "/var/jb/usr", "/var/jb/Library",
            env.appBundlePath,
        ]
        env.contents["/var/jb"] = ["usr", "Library", "bin"]
        env.environment["JB_ROOT_PATH"] = "/var/jb"
        env.images = [
            "/private/var/containers/Bundle/Application/AAAA/App.app/App",
            "/var/jb/usr/lib/libellekit.dylib",
        ]
        env.openableSchemes = ["sileo", "zbra"]
        env.rootWritable = false
        return env
    }
}
