//
//  SignalCatalog.swift
//  JailbreakChecker
//
//  The updatable data layer of Project Credence (report P6, §6.1:
//  "SignalCatalog.swift — updatable weights/paths — data-driven").
//  Every path table, scheme list, tripwire target, and per-signal prior
//  override lives here so the catalog can be retuned without touching
//  probe logic. In this build the catalog is compiled in; the report's
//  signed-remote-refresh mechanism (P6) requires a backend and is out
//  of scope for an offline scanner — see COMPLIANCE.md.
//
//  Source annotations reference the research document
//  (ios-jailbreak-detection-research.md) and its citation numbers.
//

import Foundation

public enum SignalCatalog {

    // MARK: - PF-1 Filesystem Overlay Probe (`file_api` group) — §6.3

    /// Rootless-era anchor paths (Dopamine / palera1n-rootless layout;
    /// palera1n-rootful binpack). [Documented, ref 9]
    public static let filesystemAnchors: [String] = [
        "/var/jb",
        "/var/jb/Applications",
        "/var/jb/usr/lib",
        "/var/jb/basebin",
        "/var/jb/Library/TweakInject",
        "/cores/binpack",
    ]

    /// A plausible jailbreak root contains at least two of these
    /// subtrees. Defeats the documented empty-decoy pattern where a
    /// hiding tool plants an empty /var/jb to satisfy naive probes
    /// [Documented, ref 9]. The TweakInject anchor (below) counts as a
    /// marker in its own right, but only when it is non-empty — see
    /// FilesystemOverlayLogic.classifyAnchor.
    public static let rootContentMarkers: [String] = ["usr", "Library", "basebin"]

    /// Legacy rootful artifacts — secondary set, low weight, aging
    /// population (§5.4 PF-1). All `low` tier.
    /// Paths that are plain files or app bundles; stat-only probes,
    /// App Store safe (existence checks never traverse private data).
    public static let legacyArtifactPaths: [(path: String, label: String)] = [
        ("/Applications/Cydia.app",                        "Cydia"),
        ("/Applications/Sileo.app",                       "Sileo (rootful install)"),
        ("/Applications/Zebra.app",                       "Zebra (rootful install)"),
        ("/var/lib/dpkg",                                 "dpkg database"),
        ("/var/lib/apt",                                  "apt database"),
        ("/etc/apt",                                      "apt configuration"),
        ("/var/lib/cydia",                                "Cydia database"),
        ("/Library/MobileSubstrate/MobileSubstrate.dylib", "MobileSubstrate"),
        ("/usr/lib/libhooker.dylib",                      "libhooker"),
        ("/usr/lib/TweakInject.dylib",                    "TweakInject"),
        ("/usr/lib/substrate",                            "Substrate directory"),
        ("/bin/sh",                                       "rootful shell"),
        ("/usr/sbin/sshd",                                "OpenSSH daemon"),
        ("/usr/libexec/sftp-server",                      "sftp server"),
        ("/private/var/stash",                            "legacy stash"),
    ]

    /// Deep-scan extension of the legacy set (older/rarer artifacts and
    /// tool chains). Still `low` tier, still App-Store-safe stat probes.
    public static let extendedArtifactPaths: [(path: String, label: String)] = [
        ("/usr/lib/libcynject.dylib",                     "Cydia Substrate injector"),
        ("/usr/lib/libcycript.dylib",                     "Cycript"),
        ("/Applications/MobileTerminal.app",              "MobileTerminal"),
        ("/Applications/Icy.app",                         "Icy installer"),
        ("/Applications/RockApp.app",                     "Rock installer"),
        ("/usr/bin/sshd",                                 "OpenSSH (alternate path)"),
        ("/etc/ssh/sshd_config",                          "sshd configuration"),
        ("/var/db/stash",                                 "legacy stash (alternate)"),
        ("/usr/local/bin",                                "JB toolchain directory"),
        ("/dev/mem",                                      "raw memory device"),
        ("/dev/kmem",                                     "kernel memory device"),
    ]

    /// Classic anchors that hiding tools sometimes leave behind as
    /// dangling symlinks after stripping the target (§6.3 decoy note).
    public static let symlinkCheckPaths: [String] = [
        "/var/jb",
        "/Applications/Cydia.app",
        "/Library/MobileSubstrate",
        "/usr/lib/substrate",
    ]

    // MARK: - PF-3 Scheme Handler Probe (`url_scheme` group) — §6.4

    /// Queried via canOpenURL. Two-or-more hits → Strong; single hit →
    /// Weak (collision-proofing) [Documented, refs 9, 16].
    /// Every scheme here MUST be declared in LSApplicationQueriesSchemes
    /// (Support/Info.plist) or the probe silently returns nothing.
    public static let urlSchemes: [String] = [
        "cydia", "sileo", "zbra", "filza", "undecimus",
    ]

    // MARK: - PF-4 Tripwire Probe (`tripwire` group) — §6.4

    /// Curated function set: libc file-API entry points plus an ObjC
    /// dispatch entry point (§6.4). Inline-hooking frameworks must
    /// rewrite these prologues (or route around them), making the act
    /// of hiding itself a signal [refs 13, 21].
    /// objc_msgSend is hand-written assembly: it is checked with the
    /// same patch-class patterns but its normal entry is not a standard
    /// compiler prologue, so no "expected prologue" assumption is made.
    public static let tripwireTargets: [String] = [
        "stat", "lstat", "access", "open", "unlink", "statfs",
        "objc_msgSend",
    ]

    /// Prologue-replacement classes for AArch64 (§6.4): B / BL immediate
    /// branches into replacement pages, BR / BLR register branches used
    /// by some trampolines, and BRK — ElleKit patches near targets with
    /// B and handles far targets via a breakpoint-class instruction +
    /// exception port [ref 13].
    public static let tripwirePatterns: [(encoding: UInt32, mask: UInt32, label: String)] = [
        (0x1400_0000, 0xFC00_0000, "B"),
        (0x9400_0000, 0xFC00_0000, "BL"),
        (0xD61F_0000, 0xFFFF_FC1F, "BR"),
        (0xD63F_0000, 0xFFFF_FC1F, "BLR"),
        (0xD420_0000, 0xFFE0_0000, "BRK"),
    ]

    // MARK: - PF-2 Loaded-Image Probe (`dyld_inventory` group) — §6.3

    /// Legitimate origin prefixes for loaded images. The app bundle and
    /// its embedded frameworks are appended at runtime from
    /// DeviceEnvironment.appBundlePath.
    /// Note: the report lists `/usr/lib/` and `/System/Library/`; the
    /// `/System/` and `/private/preboot/` entries widen this to cover
    /// cryptex-era system volumes (iOS 16+) — the defensive widening
    /// §5.4 describes as "allowlist curated per device class".
    public static let loadedImageLegitimatePrefixes: [String] = [
        "/usr/lib/",
        "/System/",
        "/private/preboot/",
    ]

    /// Well-known hooking frameworks: used only to enrich the evidence
    /// detail. Detection itself is allowlist-driven, so renames do not
    /// matter (§6.3).
    public static let knownHookingFrameworks: [String] = [
        "MobileSubstrate", "TweakInject", "Substitute", "libhooker",
        "ellekit", "cynject", "frida",
    ]

    // MARK: - PF-6 Environment Marker Probe (`env_context` group) — §6.4

    /// Presence-only environment markers with zero negative power.
    /// JB_ROOT_PATH is the Dopamine injection marker [Documented, ref 10].
    public static let environmentMarkers: [String] = ["JB_ROOT_PATH"]

    // MARK: - PF-8 Mach Exception-Port Probe (`exception_ports` group) — app-original

    /// The kernel ABI constants for this probe live in
    /// ExceptionPortLogic (they mirror mach/exception_types.h and are
    /// not tunable data). The signal's tier is Strong (0.60, the
    /// EvidenceTier default) with no per-signal override; the FP class
    /// is documented in COMPLIANCE.md §2/§6 and the prior can be
    /// retuned here once hardware validation data exists.

    // MARK: - Per-signal prior overrides (P6: catalog-overridable)

    /// Per-signal calibrated priors. The report's default calibration
    /// maps tiers to 0.90 / 0.60 / 0.15 (§5.3); overrides are used where
    /// the report's own analysis justifies a different number.
    /// Keyed by signalID.
    private static let priorOverrides: [String: Double] = [
        // The decoy-suspect case (§6.3): a directory that exists but
        // lacks expected content. Something placed it there, but it is
        // not validated jailbreak content → below the `low` default.
        "fs.overlay.decoy_suspect": 0.10,
    ]

    /// Effective prior for one evidence item. Keeps tiers authoritative
    /// unless the catalog carries an explicit override.
    public static func prior(for signalID: String, tier: EvidenceTier) -> Double {
        if let override = priorOverrides[signalID] {
            return min(max(override, 1e-6), 1 - 1e-6)
        }
        return tier.defaultPrior
    }

    // MARK: - Informational (never scored)

    /// Human-readable provenance lines shown in the evidence sheet.
    public static let familyDescriptions: [String: String] = [
        "file_api":        "PF-1 · Filesystem overlay probe (anchor set + content validation)",
        "dyld_inventory":  "PF-2 · Loaded-image allowlist probe",
        "url_scheme":      "PF-3 · Scheme handler probe (two-hit rule)",
        "tripwire":        "PF-4 · API tripwire (prologue patch classes)",
        "env_context":     "PF-6 · Environment markers & mount state (presence-only)",
        "attestation":     "PF-7 · App Attest backstop (informational in this build)",
        "exception_ports": "PF-8 · Mach exception-port self-inspection (app-original)",
    ]
}
