#!/usr/bin/env python3
"""Generate JailbreakChecker.xcodeproj/project.pbxproj.

Explicit (non-synchronized) project format, objectVersion 56, which
opens cleanly in Xcode 15/16/26. Three targets:
  - JailbreakChecker (SwiftUI app, deployment target 16.0)
  - JailbreakCheckerUIKit (legacy UIKit app, deployment target 13.0;
    compiles Core/ + Engine/ + Detection/ + App/UIKit/ + App/UI/FogRenderer.swift
    — no SwiftUI)
  - JailbreakCheckerTests (hosted unit test bundle)

File lists are auto-discovered from the source tree so the project can
never drift from the files on disk. Re-run after adding/removing files:
  python3 tools/gen_pbxproj.py
"""
import os

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)  # tools/ -> project root
OUT = os.path.join(ROOT, "JailbreakChecker.xcodeproj", "project.pbxproj")


def uuidify(seed_text: str) -> str:
    """Deterministic 24-hex ID from a seed (stable regeneration)."""
    h = 0xCBF29CE484222325
    for ch in seed_text:
        h ^= ord(ch)
        h = (h * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
    return f"{h:024X}"[:24].upper()


def discover():
    """Walk App/ (app sources + assets), Core/ (app sources), Tests/
    (test sources)."""
    app_swift, app_assets, core, tests = [], [], [], []
    for base, swift_bucket, assets_ok in [
        ("App", app_swift, True), ("Core", core, False), ("Tests", tests, False),
    ]:
        for dirpath, dirs, files in os.walk(os.path.join(ROOT, base)):
            rel_dir = os.path.relpath(dirpath, ROOT)
            # Asset catalogs are directories: record them, then prune so
            # os.walk does not descend inside.
            for d in sorted(dirs):
                if d.endswith(".xcassets"):
                    if assets_ok:
                        app_assets.append(
                            os.path.join(rel_dir, d).replace(os.sep, "/"))
            dirs[:] = [d for d in sorted(dirs) if not d.endswith(".xcassets")]
            for f in sorted(files):
                rel = os.path.join(rel_dir, f).replace(os.sep, "/")
                if f.endswith(".swift"):
                    swift_bucket.append(rel)
    return app_swift, app_assets, core, tests


def filetype(path: str) -> str:
    if path.endswith(".xcassets"):
        return "folder.assetcatalog"
    if path.endswith(".plist"):
        return "text.plist.xml"
    return "sourcecode.swift"


APP_SOURCES_ALL, APP_ASSETS, CORE_SOURCES, TEST_SOURCES = discover()

# SwiftUI app target: everything under App/ except the legacy UIKit
# interface (App/UIKit/ carries its own @main entry point, which would
# collide with the SwiftUI @main).
APP_SOURCES = [f for f in APP_SOURCES_ALL
               if not f.startswith("App/UIKit/")]
# Legacy UIKit target: its own interface layer plus the shared engine,
# platform bindings, and the shared fog renderer. UIKitFogView.swift
# drives FogRenderer directly, so the renderer MUST be compiled into this
# target too (it lives under App/UI/ because the SwiftUI layer shares it).
# No SwiftUI-dependent file is compiled here.
UIKIT_APP_SOURCES = [f for f in APP_SOURCES_ALL
                     if f.startswith(("App/Engine/", "App/Detection/", "App/UIKit/"))
                     or f == "App/UI/FogRenderer.swift"]
UIKIT_SOURCES = sorted(set(CORE_SOURCES + UIKIT_APP_SOURCES))

ALL_FILES = sorted(set(APP_SOURCES_ALL + APP_ASSETS + CORE_SOURCES + TEST_SOURCES
                       + ["Support/Info.plist"]))

for f in ALL_FILES:
    assert os.path.exists(os.path.join(ROOT, f)), f"missing file: {f}"

UID = {}
for f in ALL_FILES:
    UID[("fileref", f)] = uuidify("fileref:" + f)
    UID[("buildfile", f)] = uuidify("buildfile:" + f)
    # Shared sources compile into two targets: each needs its own
    # PBXBuildFile object (a build file belongs to one phase).
    UID[("uikit_buildfile", f)] = uuidify("uikit-buildfile:" + f)
    UID[("uikit_res_buildfile", f)] = uuidify("uikit-res-buildfile:" + f)
UID["project"] = uuidify("pbxproject")
UID["main_group"] = uuidify("maingroup")
UID["products_group"] = uuidify("products")
UID["app_group"] = uuidify("group:App")
UID["core_group"] = uuidify("group:Core")
UID["tests_group"] = uuidify("group:Tests")
UID["support_group"] = uuidify("group:Support")
UID["app_fileref"] = uuidify("product:app")
UID["tests_fileref"] = uuidify("product:tests")
UID["uikit_fileref"] = uuidify("product:uikit")
UID["app_target"] = uuidify("target:app")
UID["tests_target"] = uuidify("target:tests")
UID["uikit_target"] = uuidify("target:uikit")
UID["app_sources_phase"] = uuidify("phase:sources:app")
UID["app_frameworks_phase"] = uuidify("phase:frameworks:app")
UID["app_resources_phase"] = uuidify("phase:resources:app")
UID["tests_sources_phase"] = uuidify("phase:sources:tests")
UID["tests_frameworks_phase"] = uuidify("phase:frameworks:tests")
UID["uikit_sources_phase"] = uuidify("phase:sources:uikit")
UID["uikit_frameworks_phase"] = uuidify("phase:frameworks:uikit")
UID["uikit_resources_phase"] = uuidify("phase:resources:uikit")
UID["proxy"] = uuidify("containerproxy")
UID["dependency"] = uuidify("targetdependency")
UID["proj_config_list"] = uuidify("configlist:project")
UID["app_config_list"] = uuidify("configlist:app")
UID["tests_config_list"] = uuidify("configlist:tests")
UID["uikit_config_list"] = uuidify("configlist:uikit")
for cfg in ("proj-debug", "proj-release", "app-debug", "app-release",
            "tests-debug", "tests-release", "uikit-debug", "uikit-release"):
    UID[("config", cfg)] = uuidify("config:" + cfg)

L = []
L.append("// !$*UTF8*$!")
L.append("{")
L.append("\tarchiveVersion = 1;")
L.append("\tobjectVersion = 56;")
L.append("\tobjects = {")
L.append("")

# ---------------- PBXBuildFile ----------------
L.append("/* Begin PBXBuildFile section */")
for f in APP_SOURCES + CORE_SOURCES:
    L.append(f'\t\t{UID[("buildfile", f)]} /* {os.path.basename(f)} in Sources */ '
             f'= {{isa = PBXBuildFile; fileRef = {UID[("fileref", f)]} /* {os.path.basename(f)} */; }};')
for f in APP_ASSETS:
    L.append(f'\t\t{UID[("buildfile", f)]} /* {os.path.basename(f)} in Resources */ '
             f'= {{isa = PBXBuildFile; fileRef = {UID[("fileref", f)]} /* {os.path.basename(f)} */; }};')
for f in TEST_SOURCES:
    L.append(f'\t\t{UID[("buildfile", f)]} /* {os.path.basename(f)} in Sources */ '
             f'= {{isa = PBXBuildFile; fileRef = {UID[("fileref", f)]} /* {os.path.basename(f)} */; }};')
for f in UIKIT_SOURCES:
    L.append(f'\t\t{UID[("uikit_buildfile", f)]} /* {os.path.basename(f)} in Sources */ '
             f'= {{isa = PBXBuildFile; fileRef = {UID[("fileref", f)]} /* {os.path.basename(f)} */; }};')
for f in APP_ASSETS:
    L.append(f'\t\t{UID[("uikit_res_buildfile", f)]} /* {os.path.basename(f)} in Resources */ '
             f'= {{isa = PBXBuildFile; fileRef = {UID[("fileref", f)]} /* {os.path.basename(f)} */; }};')
L.append("/* End PBXBuildFile section */")
L.append("")

# ---------------- PBXFileReference ----------------
L.append("/* Begin PBXFileReference section */")
L.append(f'\t\t{UID["app_fileref"]} /* JailbreakChecker.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = JailbreakChecker.app; sourceTree = BUILT_PRODUCTS_DIR; }};')
L.append(f'\t\t{UID["tests_fileref"]} /* JailbreakCheckerTests.xctest */ = {{isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = JailbreakCheckerTests.xctest; sourceTree = BUILT_PRODUCTS_DIR; }};')
L.append(f'\t\t{UID["uikit_fileref"]} /* JailbreakCheckerUIKit.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = JailbreakCheckerUIKit.app; sourceTree = BUILT_PRODUCTS_DIR; }};')
for f in ALL_FILES:
    name = os.path.basename(f)
    L.append(f'\t\t{UID[("fileref", f)]} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = {filetype(f)}; path = "{name}"; sourceTree = "<group>"; }};')
L.append("/* End PBXFileReference section */")
L.append("")

# ---------------- PBXGroup ----------------
# Build a nested tree per top-level folder; emit one PBXGroup per node.
GROUP_BLOCKS = []


def emit_group(name, node, gid, parent_key):
    lines = [f'\t\t{gid} /* {name} */ = {{', "\t\t\tisa = PBXGroup;", "\t\t\tchildren = ("]
    for sub in sorted(k for k in node if k != "__files__"):
        sub_key = f"{parent_key}/{sub}"
        sub_gid = uuidify("subgroup:" + sub_key)
        emit_group(sub, node[sub], sub_gid, sub_key)
        lines.append(f'\t\t\t\t{sub_gid} /* {sub} */,')
    for f in sorted(node.get("__files__", [])):
        lines.append(f'\t\t\t\t{UID[("fileref", f)]} /* {os.path.basename(f)} */,')
    lines.append("\t\t\t);")
    lines.append(f'\t\t\tpath = "{name}";')
    lines.append(f'\t\t\tsourceTree = "<group>";')
    lines.append("\t\t};")
    GROUP_BLOCKS.append("\n".join(lines))


def build_tree(paths):
    tree = {}
    for path in paths:
        node = tree
        for part in path.split("/")[1:-1]:
            node = node.setdefault(part, {})
        node.setdefault("__files__", []).append(path)
    return tree


def top_children(tree, base_key):
    kids = []
    for sub in sorted(k for k in tree if k != "__files__"):
        kids.append(f'\t\t\t\t{uuidify("subgroup:" + base_key + "/" + sub)} /* {sub} */,')
    for f in sorted(tree.get("__files__", [])):
        kids.append(f'\t\t\t\t{UID[("fileref", f)]} /* {os.path.basename(f)} */,')
    return kids


app_tree = build_tree(APP_SOURCES_ALL + APP_ASSETS)
core_tree = build_tree(CORE_SOURCES)
tests_tree = build_tree(TEST_SOURCES)
for key, tree in (("App", app_tree), ("Core", core_tree), ("Tests", tests_tree)):
    for sub in [k for k in tree if k != "__files__"]:
        emit_group(sub, tree[sub], uuidify("subgroup:" + key + "/" + sub), key + "/" + sub)

L.append("/* Begin PBXGroup section */")
L.append(f'\t\t{UID["main_group"]} /* main group */ = {{')
L.append("\t\t\tisa = PBXGroup;")
L.append("\t\t\tchildren = (")
L.append(f'\t\t\t\t{UID["app_group"]} /* App */,')
L.append(f'\t\t\t\t{UID["core_group"]} /* Core */,')
L.append(f'\t\t\t\t{UID["support_group"]} /* Support */,')
L.append(f'\t\t\t\t{UID["tests_group"]} /* Tests */,')
L.append(f'\t\t\t\t{UID["products_group"]} /* Products */,')
L.append("\t\t\t);")
L.append("\t\t\tsourceTree = \"<group>\";")
L.append("\t\t};")
L.append(f'\t\t{UID["products_group"]} /* Products */ = {{')
L.append("\t\t\tisa = PBXGroup;")
L.append("\t\t\tchildren = (")
L.append(f'\t\t\t\t{UID["app_fileref"]} /* JailbreakChecker.app */,')
L.append(f'\t\t\t\t{UID["tests_fileref"]} /* JailbreakCheckerTests.xctest */,')
L.append(f'\t\t\t\t{UID["uikit_fileref"]} /* JailbreakCheckerUIKit.app */,')
L.append("\t\t\t);")
L.append("\t\t\tname = Products;")
L.append("\t\t\tsourceTree = \"<group>\";")
L.append("\t\t};")
L.append(f'\t\t{UID["app_group"]} /* App */ = {{')
L.append("\t\t\tisa = PBXGroup;")
L.append("\t\t\tchildren = (")
L.extend(top_children(app_tree, "App"))
L.append("\t\t\t);")
L.append("\t\t\tpath = App;")
L.append("\t\t\tsourceTree = \"<group>\";")
L.append("\t\t};")
L.append(f'\t\t{UID["core_group"]} /* Core */ = {{')
L.append("\t\t\tisa = PBXGroup;")
L.append("\t\t\tchildren = (")
L.extend(top_children(core_tree, "Core"))
L.append("\t\t\t);")
L.append("\t\t\tpath = Core;")
L.append("\t\t\tsourceTree = \"<group>\";")
L.append("\t\t};")
L.append(f'\t\t{UID["tests_group"]} /* Tests */ = {{')
L.append("\t\t\tisa = PBXGroup;")
L.append("\t\t\tchildren = (")
L.extend(top_children(tests_tree, "Tests"))
L.append("\t\t\t);")
L.append("\t\t\tpath = Tests;")
L.append("\t\t\tsourceTree = \"<group>\";")
L.append("\t\t};")
L.append(f'\t\t{UID["support_group"]} /* Support */ = {{')
L.append("\t\t\tisa = PBXGroup;")
L.append("\t\t\tchildren = (")
L.append(f'\t\t\t\t{UID[("fileref", "Support/Info.plist")]} /* Info.plist */,')
L.append("\t\t\t);")
L.append("\t\t\tpath = Support;")
L.append("\t\t\tsourceTree = \"<group>\";")
L.append("\t\t};")
for block in GROUP_BLOCKS:
    L.append(block)
L.append("/* End PBXGroup section */")
L.append("")

# ---------------- PBXNativeTarget ----------------
L.append("/* Begin PBXNativeTarget section */")
L.append(f'\t\t{UID["app_target"]} /* JailbreakChecker */ = {{')
L.append("\t\t\tisa = PBXNativeTarget;")
L.append(f'\t\t\tbuildConfigurationList = {UID["app_config_list"]} /* Build configuration list for PBXNativeTarget "JailbreakChecker" */;')
L.append("\t\t\tbuildPhases = (")
L.append(f'\t\t\t\t{UID["app_sources_phase"]} /* Sources */,')
L.append(f'\t\t\t\t{UID["app_frameworks_phase"]} /* Frameworks */,')
L.append(f'\t\t\t\t{UID["app_resources_phase"]} /* Resources */,')
L.append("\t\t\t);")
L.append("\t\t\tbuildRules = ();")
L.append("\t\t\tdependencies = ();")
L.append("\t\t\tname = JailbreakChecker;")
L.append("\t\t\tpackageProductDependencies = ();")
L.append("\t\t\tproductName = JailbreakChecker;")
L.append(f'\t\t\tproductReference = {UID["app_fileref"]} /* JailbreakChecker.app */;')
L.append('\t\t\tproductType = "com.apple.product-type.application";')
L.append("\t\t};")
L.append(f'\t\t{UID["uikit_target"]} /* JailbreakCheckerUIKit */ = {{')
L.append("\t\t\tisa = PBXNativeTarget;")
L.append(f'\t\t\tbuildConfigurationList = {UID["uikit_config_list"]} /* Build configuration list for PBXNativeTarget "JailbreakCheckerUIKit" */;')
L.append("\t\t\tbuildPhases = (")
L.append(f'\t\t\t\t{UID["uikit_sources_phase"]} /* Sources */,')
L.append(f'\t\t\t\t{UID["uikit_frameworks_phase"]} /* Frameworks */,')
L.append(f'\t\t\t\t{UID["uikit_resources_phase"]} /* Resources */,')
L.append("\t\t\t);")
L.append("\t\t\tbuildRules = ();")
L.append("\t\t\tdependencies = ();")
L.append("\t\t\tname = JailbreakCheckerUIKit;")
L.append("\t\t\tpackageProductDependencies = ();")
L.append("\t\t\tproductName = JailbreakCheckerUIKit;")
L.append(f'\t\t\tproductReference = {UID["uikit_fileref"]} /* JailbreakCheckerUIKit.app */;')
L.append('\t\t\tproductType = "com.apple.product-type.application";')
L.append("\t\t};")
L.append(f'\t\t{UID["tests_target"]} /* JailbreakCheckerTests */ = {{')
L.append("\t\t\tisa = PBXNativeTarget;")
L.append(f'\t\t\tbuildConfigurationList = {UID["tests_config_list"]} /* Build configuration list for PBXNativeTarget "JailbreakCheckerTests" */;')
L.append("\t\t\tbuildPhases = (")
L.append(f'\t\t\t\t{UID["tests_sources_phase"]} /* Sources */,')
L.append(f'\t\t\t\t{UID["tests_frameworks_phase"]} /* Frameworks */,')
L.append("\t\t\t);")
L.append("\t\t\tbuildRules = ();")
L.append("\t\t\tdependencies = (")
L.append(f'\t\t\t\t{UID["dependency"]} /* PBXTargetDependency */,')
L.append("\t\t\t);")
L.append("\t\t\tname = JailbreakCheckerTests;")
L.append("\t\t\tpackageProductDependencies = ();")
L.append("\t\t\tproductName = JailbreakCheckerTests;")
L.append(f'\t\t\tproductReference = {UID["tests_fileref"]} /* JailbreakCheckerTests.xctest */;')
L.append('\t\t\tproductType = "com.apple.product-type.bundle.unit-test";')
L.append("\t\t};")
L.append("/* End PBXNativeTarget section */")
L.append("")

# ---------------- PBXProject ----------------
L.append("/* Begin PBXProject section */")
L.append(f'\t\t{UID["project"]} /* Project object */ = {{')
L.append("\t\t\tisa = PBXProject;")
L.append("\t\t\tattributes = {")
L.append("\t\t\t\tBuildIndependentTargetsInParallel = 1;")
L.append("\t\t\t\tLastSwiftUpdateCheck = 1600;")
L.append("\t\t\t\tLastUpgradeCheck = 1600;")
L.append("\t\t\t\tTargetAttributes = {")
L.append(f'\t\t\t\t\t{UID["app_target"]} = {{')
L.append("\t\t\t\t\t\tCreatedOnToolsVersion = 16.0;")
L.append("\t\t\t\t\t};")
L.append(f'\t\t\t\t\t{UID["tests_target"]} = {{')
L.append("\t\t\t\t\t\tCreatedOnToolsVersion = 16.0;")
L.append("\t\t\t\t\t\tTestTargetID = " + UID["app_target"] + ";")
L.append("\t\t\t\t\t};")
L.append(f'\t\t\t\t\t{UID["uikit_target"]} = {{')
L.append("\t\t\t\t\t\tCreatedOnToolsVersion = 16.0;")
L.append("\t\t\t\t\t};")
L.append("\t\t\t\t};")
L.append("\t\t\t};")
L.append(f'\t\t\tbuildConfigurationList = {UID["proj_config_list"]} /* Build configuration list for PBXProject "JailbreakChecker" */;')
L.append("\t\t\tdevelopmentRegion = en;")
L.append("\t\t\thasScannedForEncodings = 0;")
L.append("\t\t\tknownRegions = (")
L.append("\t\t\t\ten,")
L.append("\t\t\t\tBase,")
L.append("\t\t\t);")
L.append(f'\t\t\tmainGroup = {UID["main_group"]};')
L.append(f'\t\t\tproductRefGroup = {UID["products_group"]} /* Products */;')
L.append('\t\t\tprojectDirPath = "";')
L.append('\t\t\tprojectRoot = "";')
L.append("\t\t\ttargets = (")
L.append(f'\t\t\t\t{UID["app_target"]} /* JailbreakChecker */,')
L.append(f'\t\t\t\t{UID["tests_target"]} /* JailbreakCheckerTests */,')
L.append(f'\t\t\t\t{UID["uikit_target"]} /* JailbreakCheckerUIKit */,')
L.append("\t\t\t);")
L.append("\t\t};")
L.append("/* End PBXProject section */")
L.append("")

# ---------------- proxy + dependency ----------------
L.append("/* Begin PBXContainerItemProxy section */")
L.append(f'\t\t{UID["proxy"]} /* PBXContainerItemProxy */ = {{')
L.append("\t\t\tisa = PBXContainerItemProxy;")
L.append(f'\t\t\tcontainerPortal = {UID["project"]} /* Project object */;')
L.append("\t\t\tproxyType = 1;")
L.append(f'\t\t\tremoteGlobalIDString = {UID["app_target"]};')
L.append("\t\t\tremoteInfo = JailbreakChecker;")
L.append("\t\t};")
L.append("/* End PBXContainerItemProxy section */")
L.append("")
L.append("/* Begin PBXTargetDependency section */")
L.append(f'\t\t{UID["dependency"]} /* PBXTargetDependency */ = {{')
L.append("\t\t\tisa = PBXTargetDependency;")
L.append(f'\t\t\ttarget = {UID["app_target"]} /* JailbreakChecker */;')
L.append(f'\t\t\ttargetProxy = {UID["proxy"]} /* PBXContainerItemProxy */;')
L.append("\t\t};")
L.append("/* End PBXTargetDependency section */")
L.append("")

# ---------------- Build phases ----------------
L.append("/* Begin PBXSourcesBuildPhase section */")
L.append(f'\t\t{UID["app_sources_phase"]} /* Sources */ = {{')
L.append("\t\t\tisa = PBXSourcesBuildPhase;")
L.append("\t\t\tbuildActionMask = 2147483647;")
L.append("\t\t\tfiles = (")
for f in APP_SOURCES + CORE_SOURCES:
    L.append(f'\t\t\t\t{UID[("buildfile", f)]} /* {os.path.basename(f)} in Sources */,')
L.append("\t\t\t);")
L.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
L.append("\t\t};")
L.append(f'\t\t{UID["tests_sources_phase"]} /* Sources */ = {{')
L.append("\t\t\tisa = PBXSourcesBuildPhase;")
L.append("\t\t\tbuildActionMask = 2147483647;")
L.append("\t\t\tfiles = (")
for f in TEST_SOURCES:
    L.append(f'\t\t\t\t{UID[("buildfile", f)]} /* {os.path.basename(f)} in Sources */,')
L.append("\t\t\t);")
L.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
L.append("\t\t};")
L.append(f'\t\t{UID["uikit_sources_phase"]} /* Sources */ = {{')
L.append("\t\t\tisa = PBXSourcesBuildPhase;")
L.append("\t\t\tbuildActionMask = 2147483647;")
L.append("\t\t\tfiles = (")
for f in UIKIT_SOURCES:
    L.append(f'\t\t\t\t{UID[("uikit_buildfile", f)]} /* {os.path.basename(f)} in Sources */,')
L.append("\t\t\t);")
L.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
L.append("\t\t};")
L.append("/* End PBXSourcesBuildPhase section */")
L.append("")
L.append("/* Begin PBXFrameworksBuildPhase section */")
for uid in (UID["app_frameworks_phase"], UID["tests_frameworks_phase"],
            UID["uikit_frameworks_phase"]):
    L.append(f'\t\t{uid} /* Frameworks */ = {{')
    L.append("\t\t\tisa = PBXFrameworksBuildPhase;")
    L.append("\t\t\tbuildActionMask = 2147483647;")
    L.append("\t\t\tfiles = ();")
    L.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    L.append("\t\t};")
L.append("/* End PBXFrameworksBuildPhase section */")
L.append("")
L.append("/* Begin PBXResourcesBuildPhase section */")
L.append(f'\t\t{UID["app_resources_phase"]} /* Resources */ = {{')
L.append("\t\t\tisa = PBXResourcesBuildPhase;")
L.append("\t\t\tbuildActionMask = 2147483647;")
L.append("\t\t\tfiles = (")
for f in APP_ASSETS:
    L.append(f'\t\t\t\t{UID[("buildfile", f)]} /* {os.path.basename(f)} in Resources */,')
L.append("\t\t\t);")
L.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
L.append("\t\t};")
L.append(f'\t\t{UID["uikit_resources_phase"]} /* Resources */ = {{')
L.append("\t\t\tisa = PBXResourcesBuildPhase;")
L.append("\t\t\tbuildActionMask = 2147483647;")
L.append("\t\t\tfiles = (")
for f in APP_ASSETS:
    L.append(f'\t\t\t\t{UID[("uikit_res_buildfile", f)]} /* {os.path.basename(f)} in Resources */,')
L.append("\t\t\t);")
L.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
L.append("\t\t};")
L.append("/* End PBXResourcesBuildPhase section */")
L.append("")

# ---------------- XCBuildConfiguration ----------------
proj_common_debug = """\t\t\t\tALWAYS_SEARCH_USER_PATHS = NO;
\t\t\t\tASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS = YES;
\t\t\t\tCLANG_ANALYZER_NONNULL = YES;
\t\t\t\tCLANG_ENABLE_MODULES = YES;
\t\t\t\tCLANG_ENABLE_OBJC_ARC = YES;
\t\t\t\tCLANG_WARN_BOOL_CONVERSION = YES;
\t\t\t\tCLANG_WARN_UNREACHABLE_CODE = YES;
\t\t\t\tDEBUG_INFORMATION_FORMAT = dwarf;
\t\t\t\tENABLE_TESTABILITY = YES;
\t\t\t\tENABLE_USER_SCRIPT_SANDBOXING = YES;
\t\t\t\tGCC_C_LANGUAGE_STANDARD = gnu17;
\t\t\t\tGCC_DYNAMIC_NO_PIC = NO;
\t\t\t\tGCC_OPTIMIZATION_LEVEL = 0;
\t\t\t\tGCC_PREPROCESSOR_DEFINITIONS = (
\t\t\t\t\t"DEBUG=1",
\t\t\t\t\t"$(inherited)",
\t\t\t\t);
\t\t\t\tGCC_WARN_ABOUT_RETURN_TYPE = YES_ERROR;
\t\t\t\tGCC_WARN_UNINITIALIZED_AUTOS = YES_AGGRESSIVE;
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 16.0;
\t\t\t\tLOCALIZATION_PREFERS_STRING_CATALOGS = YES;
\t\t\t\tMTL_ENABLE_DEBUG_INFO = INCLUDE_SOURCE;
\t\t\t\tONLY_ACTIVE_ARCH = YES;
\t\t\t\tSDKROOT = iphoneos;
\t\t\t\tSWIFT_ACTIVE_COMPILATION_CONDITIONS = "DEBUG $(inherited)";
\t\t\t\tSWIFT_OPTIMIZATION_LEVEL = "-Onone";
\t\t\t\tSWIFT_VERSION = 5.0;"""
proj_common_release = proj_common_debug \
    .replace("DEBUG_INFORMATION_FORMAT = dwarf;", 'DEBUG_INFORMATION_FORMAT = "dwarf-with-dsym";') \
    .replace("ENABLE_TESTABILITY = YES;", "ENABLE_TESTABILITY = NO;") \
    .replace('SWIFT_ACTIVE_COMPILATION_CONDITIONS = "DEBUG $(inherited)";',
             'SWIFT_ACTIVE_COMPILATION_CONDITIONS = "$(inherited)";') \
    .replace('SWIFT_OPTIMIZATION_LEVEL = "-Onone";', 'SWIFT_OPTIMIZATION_LEVEL = "-O";') \
    .replace("GCC_OPTIMIZATION_LEVEL = 0;", "GCC_OPTIMIZATION_LEVEL = s;") \
    .replace("ONLY_ACTIVE_ARCH = YES;", "ONLY_ACTIVE_ARCH = NO;") \
    .replace("MTL_ENABLE_DEBUG_INFO = INCLUDE_SOURCE;", "MTL_ENABLE_DEBUG_INFO = NO;")

app_settings = """\t\t\t\tASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
\t\t\t\tASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;
\t\t\t\tCODE_SIGN_STYLE = Automatic;
\t\t\t\tCURRENT_PROJECT_VERSION = 1;
\t\t\t\tDEVELOPMENT_TEAM = "";
\t\t\t\tENABLE_PREVIEWS = YES;
\t\t\t\tGENERATE_INFOPLIST_FILE = YES;
\t\t\t\tINFOPLIST_FILE = Support/Info.plist;
\t\t\t\tINFOPLIST_KEY_CFBundleDisplayName = "Jailbreak Checker";
\t\t\t\tINFOPLIST_KEY_UIApplicationSceneManifest_Generation = YES;
\t\t\t\tINFOPLIST_KEY_UIApplicationSupportsIndirectInputEvents = YES;
\t\t\t\tINFOPLIST_KEY_UILaunchScreen_Generation = YES;
\t\t\t\tINFOPLIST_KEY_UISupportedInterfaceOrientations = "UIInterfaceOrientationPortrait UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight";
\t\t\t\tLD_RUNPATH_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"@executable_path/Frameworks",
\t\t\t\t);
\t\t\t\tMARKETING_VERSION = 1.0;
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = com.vibecoderclone.jailbrek-detector;
\t\t\t\tPRODUCT_NAME = "$(TARGET_NAME)";
\t\t\t\tSWIFT_EMIT_LOC_STRINGS = YES;
\t\t\t\tTARGETED_DEVICE_FAMILY = "1,2";"""

tests_settings = """\t\t\t\tBUNDLE_LOADER = "$(TEST_HOST)";
\t\t\t\tCODE_SIGN_STYLE = Automatic;
\t\t\t\tGENERATE_INFOPLIST_FILE = YES;
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 16.0;
\t\t\t\tLD_RUNPATH_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"@executable_path/Frameworks",
\t\t\t\t\t"@loader_path/Frameworks",
\t\t\t\t);
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = com.vibecoderclone.jailbrek-detector.tests;
\t\t\t\tPRODUCT_NAME = "$(TARGET_NAME)";
\t\t\t\tSWIFT_EMIT_LOC_STRINGS = NO;
\t\t\t\tSWIFT_VERSION = 5.0;
\t\t\t\tTARGETED_DEVICE_FAMILY = "1,2";
\t\t\t\tTEST_HOST = "$(BUILT_PRODUCTS_DIR)/JailbreakChecker.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/JailbreakChecker";"""

# Legacy UIKit target: deployment target 13.0 (the Swift Concurrency
# back-deployment floor). No scene manifest — classic UIApplicationDelegate
# lifecycle. Shares Support/Info.plist for LSApplicationQueriesSchemes.
uikit_settings = """\t\t\t\tASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
\t\t\t\tASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;
\t\t\t\tCODE_SIGN_STYLE = Automatic;
\t\t\t\tCURRENT_PROJECT_VERSION = 1;
\t\t\t\tDEVELOPMENT_TEAM = "";
\t\t\t\tGENERATE_INFOPLIST_FILE = YES;
\t\t\t\tINFOPLIST_FILE = Support/Info.plist;
\t\t\t\tINFOPLIST_KEY_CFBundleDisplayName = "Jailbreak Checker";
\t\t\t\tINFOPLIST_KEY_UIApplicationSupportsIndirectInputEvents = YES;
\t\t\t\tINFOPLIST_KEY_UILaunchScreen_Generation = YES;
\t\t\t\tINFOPLIST_KEY_UISupportedInterfaceOrientations = "UIInterfaceOrientationPortrait UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight";
\t\t\t\tINFOPLIST_KEY_UIUserInterfaceStyle = Dark;
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 13.0;
\t\t\t\tLD_RUNPATH_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"@executable_path/Frameworks",
\t\t\t\t);
\t\t\t\tMARKETING_VERSION = 1.0;
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = com.vibecoderclone.jailbrek-detector.uikit;
\t\t\t\tPRODUCT_NAME = "$(TARGET_NAME)";
\t\t\t\tSWIFT_EMIT_LOC_STRINGS = YES;
\t\t\t\tTARGETED_DEVICE_FAMILY = "1,2";"""

L.append("/* Begin XCBuildConfiguration section */")
for cfg, common in (("proj-debug", proj_common_debug), ("proj-release", proj_common_release)):
    name = "Debug" if cfg.endswith("debug") else "Release"
    L.append(f'\t\t{UID[("config", cfg)]} /* {name} */ = {{')
    L.append("\t\t\tisa = XCBuildConfiguration;")
    L.append("\t\t\tbuildSettings = {")
    L.append(common)
    L.append("\t\t\t};")
    L.append(f'\t\t\tname = {name};')
    L.append("\t\t};")
for cfg, settings in (("app-debug", app_settings), ("app-release", app_settings)):
    name = "Debug" if cfg.endswith("debug") else "Release"
    L.append(f'\t\t{UID[("config", cfg)]} /* {name} */ = {{')
    L.append("\t\t\tisa = XCBuildConfiguration;")
    L.append("\t\t\tbuildSettings = {")
    L.append(settings)
    L.append("\t\t\t};")
    L.append(f'\t\t\tname = {name};')
    L.append("\t\t};")
for cfg, settings in (("tests-debug", tests_settings), ("tests-release", tests_settings)):
    name = "Debug" if cfg.endswith("debug") else "Release"
    L.append(f'\t\t{UID[("config", cfg)]} /* {name} */ = {{')
    L.append("\t\t\tisa = XCBuildConfiguration;")
    L.append("\t\t\tbuildSettings = {")
    L.append(settings)
    L.append("\t\t\t};")
    L.append(f'\t\t\tname = {name};')
    L.append("\t\t};")
for cfg, settings in (("uikit-debug", uikit_settings), ("uikit-release", uikit_settings)):
    name = "Debug" if cfg.endswith("debug") else "Release"
    L.append(f'\t\t{UID[("config", cfg)]} /* {name} */ = {{')
    L.append("\t\t\tisa = XCBuildConfiguration;")
    L.append("\t\t\tbuildSettings = {")
    L.append(settings)
    L.append("\t\t\t};")
    L.append(f'\t\t\tname = {name};')
    L.append("\t\t};")
L.append("/* End XCBuildConfiguration section */")
L.append("")

# ---------------- XCConfigurationList ----------------
L.append("/* Begin XCConfigurationList section */")
for uid, nm, cl, is_proj in (
    (UID["proj_config_list"], "JailbreakChecker", ("proj-debug", "proj-release"), True),
    (UID["app_config_list"], "JailbreakChecker", ("app-debug", "app-release"), False),
    (UID["tests_config_list"], "JailbreakCheckerTests", ("tests-debug", "tests-release"), False),
    (UID["uikit_config_list"], "JailbreakCheckerUIKit", ("uikit-debug", "uikit-release"), False),
):
    comment = (f'Build configuration list for PBXProject "{nm}"' if is_proj
               else f'Build configuration list for PBXNativeTarget "{nm}"')
    L.append(f'\t\t{uid} /* {comment} */ = {{')
    L.append("\t\t\tisa = XCConfigurationList;")
    L.append("\t\t\tbuildConfigurations = (")
    for cfg in cl:
        name = "Debug" if cfg.endswith("debug") else "Release"
        L.append(f'\t\t\t\t{UID[("config", cfg)]} /* {name} */,')
    L.append("\t\t\t);")
    L.append("\t\t\tdefaultConfigurationIsVisible = 0;")
    L.append("\t\t\tdefaultConfigurationName = Release;")
    L.append("\t\t};")
L.append("/* End XCConfigurationList section */")
L.append("")

L.append("\t};")
L.append(f'\trootObject = {UID["project"]} /* Project object */;')
L.append("}")

os.makedirs(os.path.dirname(OUT), exist_ok=True)
with open(OUT, "w") as fh:
    fh.write("\n".join(L) + "\n")

print(f"pbxproj written: {OUT}")
print(f"app sources: {len(APP_SOURCES)}  core sources: {len(CORE_SOURCES)}  "
      f"tests: {len(TEST_SOURCES)}  assets: {len(APP_ASSETS)}")
print(f"uikit target sources: {len(UIKIT_SOURCES)} "
      f"(core {len(CORE_SOURCES)} + shared {len(UIKIT_APP_SOURCES) - sum(1 for f in UIKIT_APP_SOURCES if f.startswith('App/UIKit/'))} "
      f"+ ui {sum(1 for f in UIKIT_APP_SOURCES if f.startswith('App/UIKit/'))})")
