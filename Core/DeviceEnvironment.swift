//
//  DeviceEnvironment.swift
//  JailbreakChecker
//
//  Abstraction over every OS surface the detection probes touch. The
//  probes in Core/Probes consume this protocol only, which makes them
//  unit-testable with canned environments (see Tests/MockDeviceEnvironment).
//
//  The production implementation (`LiveDeviceEnvironment`, App/Detection)
//  binds these calls to FileManager, ProcessInfo, MachO/dyld, dlsym,
//  getfsstat, UIKit and DeviceCheck. This file is Foundation-only.
//

import Foundation

public protocol DeviceEnvironment {

    /// Compile-time Simulator detection (§5.8: the Simulator never
    /// contributes evidence — hardware-only probes are gated on this).
    var isSimulator: Bool { get }

    /// Absolute path of the running app bundle (used to build the PF-2
    /// loaded-image allowlist).
    var appBundlePath: String { get }

    // MARK: Filesystem surfaces (PF-1, `file_api` group)

    /// `FileManager.fileExists(atPath:)`.
    func fileExists(_ path: String) -> Bool

    /// Existence + directory check in one call.
    func isDirectory(_ path: String) -> Bool

    /// `FileManager.contentsOfDirectory(atPath:)`, mapped to nil on
    /// failure (§6.6 error mapping: an unreadable directory is an
    /// "unknown", not evidence).
    func directoryContents(_ path: String) -> [String]?

    /// `FileManager.isExecutableFile(atPath:)`.
    func isExecutableFile(_ path: String) -> Bool

    /// lstat-based symlink detection (dangling-jailbreak-symlink cases).
    func isSymlink(_ path: String) -> Bool

    // MARK: Process environment (PF-6, `env_context` group)

    func environmentValue(forKey key: String) -> String?

    /// `sysctlbyname` wrapper returning strings; nil on failure.
    func sysctlString(_ name: String) -> String?

    // MARK: URL schemes (PF-3, `url_scheme` group)

    /// `UIApplication.canOpenURL` for a scheme; async because the live
    /// implementation hops to the main actor. Schemes must be declared
    /// in LSApplicationQueriesSchemes or this silently returns false
    /// (§6.4).
    func canOpenURLScheme(_ scheme: String) async -> Bool

    // MARK: dyld inventory (PF-2, `dyld_inventory` group)

    /// `_dyld_image_count` / `_dyld_get_image_name` snapshot.
    func loadedImagePaths() -> [String]

    // MARK: Tripwire surfaces (PF-4, `tripwire` group)

    /// dlsym(RTLD_DEFAULT, name) != nil.
    func resolveSymbol(_ name: String) -> Bool

    /// First `wordCount` 32-bit words at the resolved address of
    /// `name`. Reading these pages needs no entitlement — they are the
    /// process's own mapped image (§6.4 production notes).
    func symbolPrologueWords(_ name: String, wordCount: Int) -> [UInt32]?

    // MARK: Mach exception ports (PF-8, `exception_ports` group)

    /// Exception masks that have a registered handler at the calling
    /// process's TASK level (`task_get_exception_ports(mach_task_self_,
    /// …)`); one element per registered slot. An empty array is the
    /// stock profile (no task-level handler). nil means the Mach call
    /// failed — mapped to unknown, never evidence (§6.6).
    func taskExceptionPortMasks() -> [UInt32]?

    // MARK: Root filesystem state (PF-6 mount-flag check)

    /// Whether the root filesystem mount is writable, or nil when the
    /// mount table is unavailable (§6.6 error mapping).
    func rootFilesystemIsWritable() -> Bool?

    // MARK: App integrity surfaces (informational, PF-7 context)

    /// embedded.mobileprovision presence — informational only (dev /
    /// TestFlight / enterprise builds carry one; App Store builds do
    /// not). Never scored.
    var embeddedMobileProvisionPresent: Bool { get }

    /// `DCAppAttestService.isSupported`, or nil when DeviceCheck is
    /// unavailable. Informational only in this build: PF-7 scoring
    /// requires the server-side verification component (§6.5), which
    /// this app intentionally does not ship.
    var appAttestSupported: Bool? { get }
}
