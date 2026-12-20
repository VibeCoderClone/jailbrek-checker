//
//  LiveDeviceEnvironment.swift
//  JailbreakChecker
//
//  Production binding of `DeviceEnvironment` to Apple's public API
//  surface. This is the ONLY file in the app that touches UIKit,
//  MachO/dyld, getfsstat, dlsym, or DeviceCheck — every probe consumes
//  the protocol, which keeps the detection logic testable and the
//  platform surface auditable in one place.
//
//  Public API used here (and nothing else):
//    - FileManager                        (stat / readdir class probes)
//    - ProcessInfo                        (launch environment)
//    - sysctlbyname                       (device facts)
//    - UIApplication.canOpenURL           (PF-3, declared schemes only)
//    - _dyld_image_count/_dyld_get_image_name  (PF-2 inventory)
//    - dlsym + own mapped text pages      (PF-4 tripwires)
//    - getfsstat                          (PF-6 mount flags)
//    - DCAppAttestService.isSupported     (informational)
//

import Foundation
import Darwin
import MachO
import UIKit
import DeviceCheck

final class LiveDeviceEnvironment: DeviceEnvironment {

    // Darwin's RTLD_DEFAULT is a C macro ((void *) -2) and is not
    // imported into Swift, so the handle is constructed here. (This
    // value is iOS/macOS-specific; glibc's RTLD_DEFAULT is NULL — this
    // type is only compiled in the app target.)
    private static let rtldDefault = UnsafeMutableRawPointer(bitPattern: UInt(bitPattern: -2))

    let isSimulator: Bool
    let appBundlePath: String
    let embeddedMobileProvisionPresent: Bool
    let appAttestSupported: Bool?

    private let environment: [String: String]
    private let fileManager = FileManager.default

    init() {
        #if targetEnvironment(simulator)
        isSimulator = true
        #else
        isSimulator = false
        #endif

        appBundlePath = Bundle.main.bundlePath
        environment = ProcessInfo.processInfo.environment

        // App Store builds have no embedded.mobileprovision; dev /
        // TestFlight builds do. Informational only — never scored.
        let profilePath = Bundle.main.path(forResource: "embedded",
                                           ofType: "mobileprovision")
        embeddedMobileProvisionPresent =
            profilePath.map { FileManager.default.fileExists(atPath: $0) } ?? false

        // App Attest capability (iOS 14+, DeviceCheck framework).
        // Informational only in this build: scoring PF-7 requires the
        // server-side verification component, which this offline app
        // intentionally does not ship (see AppIntegrityModule).
        appAttestSupported = DCAppAttestService.shared.isSupported
    }

    // MARK: Filesystem surfaces

    func fileExists(_ path: String) -> Bool {
        fileManager.fileExists(atPath: path)
    }

    func isDirectory(_ path: String) -> Bool {
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: path, isDirectory: &isDir) else {
            return false
        }
        return isDir.boolValue
    }

    func directoryContents(_ path: String) -> [String]? {
        // Errors map to nil → "unknown", never evidence (§6.6).
        try? fileManager.contentsOfDirectory(atPath: path)
    }

    func isExecutableFile(_ path: String) -> Bool {
        fileManager.isExecutableFile(atPath: path)
    }

    func isSymlink(_ path: String) -> Bool {
        var st = stat()
        guard lstat(path, &st) == 0 else { return false }
        return (st.st_mode & S_IFMT) == S_IFLNK
    }

    // MARK: Process environment

    func environmentValue(forKey key: String) -> String? {
        environment[key]
    }

    func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else {
            return nil
        }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else {
            return nil
        }
        return String(cString: buffer)
    }

    // MARK: URL schemes

    func canOpenURLScheme(_ scheme: String) async -> Bool {
        guard let url = URL(string: scheme + "://") else { return false }
        // UIApplication API is main-actor-confined.
        return await MainActor.run {
            UIApplication.shared.canOpenURL(url)
        }
    }

    // MARK: dyld inventory

    func loadedImagePaths() -> [String] {
        let count = _dyld_image_count()
        var paths: [String] = []
        paths.reserveCapacity(Int(count))
        for i in 0..<count {
            guard let cName = _dyld_get_image_name(i) else { continue }
            paths.append(String(cString: cName))
        }
        return paths
    }

    // MARK: Tripwire surfaces

    func resolveSymbol(_ name: String) -> Bool {
        guard let handle = Self.rtldDefault else { return false }
        return dlsym(handle, name) != nil
    }

    func symbolPrologueWords(_ name: String, wordCount: Int) -> [UInt32]? {
        guard wordCount > 0, wordCount <= 64 else { return nil }
        guard let handle = Self.rtldDefault,
              let sym = dlsym(handle, name) else {
            return nil
        }
        let raw = UnsafeRawPointer(sym)
        var words: [UInt32] = []
        words.reserveCapacity(wordCount)
        for i in 0..<wordCount {
            let offset = i * MemoryLayout<UInt32>.size
            // The pages are the process's own mapped image; reading
            // them requires no entitlement (§6.4 production notes).
            words.append(raw.load(fromByteOffset: offset, as: UInt32.self))
        }
        return words
    }

    // MARK: Root filesystem state

    func rootFilesystemIsWritable() -> Bool? {
        let count = getfsstat(nil, 0, MNT_WAIT)
        guard count > 0 else { return nil }
        let n = Int(count)
        let buf = UnsafeMutablePointer<statfs>.allocate(capacity: n)
        defer { buf.deallocate() }
        let got = getfsstat(buf, Int32(n * MemoryLayout<statfs>.stride), MNT_WAIT)
        guard got > 0 else { return nil }

        for i in 0..<Int(got) {
            var entry = buf[i]
            // f_mntonname is a fixed-size CChar tuple; read it as a
            // null-terminated C string.
            let mountPath = withUnsafePointer(to: &entry.f_mntonname) { ptr in
                String(cString: UnsafeRawPointer(ptr)
                    .assumingMemoryBound(to: CChar.self))
            }
            if mountPath == "/" {
                return (entry.f_flags & UInt32(MNT_RDONLY)) == 0
            }
        }
        return nil
    }
}
