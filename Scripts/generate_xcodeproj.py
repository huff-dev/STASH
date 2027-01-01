"""Generate kHzLite.xcodeproj (project.pbxproj + shared scheme) from the source tree.

Run from the repository root after adding or moving Swift/resource files:

    python Scripts/generate_xcodeproj.py

The generated project uses classic PBXGroup/PBXBuildFile entries so it opens in
Xcode 14 and later (deployment target: iOS 17.0).
"""

from __future__ import annotations

import hashlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PROJECT_NAME = "kHzLite"
PRODUCT_NAME = "Stash"
PROJECT_DIR = ROOT / f"{PROJECT_NAME}.xcodeproj"
SOURCE_ROOT = ROOT / PROJECT_NAME
RESOURCES = SOURCE_ROOT / "Resources"
BUNDLE_ID = "com.khzlite.app"


def uid(key: str) -> str:
    return hashlib.md5(key.encode("utf-8")).hexdigest()[:24].upper()


def quote(value: str) -> str:
    if value == "":
        return '""'
    allowed = set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_./")
    if all(ch in allowed for ch in value) and not value.startswith("."):
        return value
    escaped = value.replace("\\", "\\\\").replace('"', '\\"')
    return f'"{escaped}"'


def settings_block(settings: dict[str, object], indent: str = "\t\t\t\t") -> str:
    lines: list[str] = []
    for key in sorted(settings):
        value = settings[key]
        if isinstance(value, list):
            lines.append(f"{indent}{key} = (")
            for item in value:
                lines.append(f"{indent}\t{quote(str(item))},")
            lines.append(f"{indent});")
        elif isinstance(value, bool):
            lines.append(f"{indent}{key} = {'YES' if value else 'NO'};")
        elif isinstance(value, (int, float)):
            lines.append(f"{indent}{key} = {value};")
        else:
            lines.append(f"{indent}{key} = {quote(str(value))};")
    return "\n".join(lines)


def main() -> None:
    swift_files = sorted(SOURCE_ROOT.rglob("*.swift"))
    if not swift_files:
        raise SystemExit("No Swift sources found under kHzLite/.")

    swift_rel = [p.relative_to(SOURCE_ROOT).as_posix() for p in swift_files]
    asset_catalog = RESOURCES / "Assets.xcassets"
    privacy_manifest = SOURCE_ROOT / "PrivacyInfo.xcprivacy"
    audio_files = sorted((RESOURCES / "Audio").glob("*.m4a"))
    audio_rel = [p.relative_to(SOURCE_ROOT).as_posix() for p in audio_files]

    reference_files = sorted((ROOT / "Reference Images").glob("*.PNG"))

    # Stable identifiers.
    project_id = uid("project")
    target_id = uid("target:kHzLite")
    main_group_id = uid("group:main")
    products_group_id = uid("group:Products")
    app_group_id = uid("group:kHzLite")
    reference_group_id = uid("group:Reference Images")
    product_ref_id = uid(f"product:{PRODUCT_NAME}.app")
    assets_ref_id = uid("ref:Resources/Assets.xcassets")
    sources_phase_id = uid("phase:Sources")
    frameworks_phase_id = uid("phase:Frameworks")
    resources_phase_id = uid("phase:Resources")
    project_config_list_id = uid("configlist:project")
    target_config_list_id = uid("configlist:target")
    project_debug_id = uid("config:project:Debug")
    project_release_id = uid("config:project:Release")
    target_debug_id = uid("config:target:Debug")
    target_release_id = uid("config:target:Release")

    def file_ref(rel: str) -> str:
        return uid(f"ref:kHzLite/{rel}")

    def build_file(rel: str) -> str:
        return uid(f"build:kHzLite/{rel}")

    def group_id(rel: str) -> str:
        return app_group_id if rel == "" else uid(f"group:kHzLite/{rel}")

    # ------------------------------------------------------------------ groups
    group_dirs: set[str] = {""}
    for rel in swift_rel + audio_rel:
        parts = rel.split("/")[:-1]
        for depth in range(1, len(parts) + 1):
            group_dirs.add("/".join(parts[:depth]))
    group_dirs.add("Resources")

    file_paths = swift_rel + audio_rel
    children_groups: dict[str, list[str]] = {d: [] for d in group_dirs}
    children_files: dict[str, list[str]] = {d: [] for d in group_dirs}
    for directory in sorted(group_dirs):
        if directory == "":
            continue
        parent = "/".join(directory.split("/")[:-1])
        children_groups[parent].append(directory)
    for rel in file_paths:
        parent = "/".join(rel.split("/")[:-1])
        children_files[parent].append(rel)

    # ------------------------------------------------------------------ pbxproj
    out: list[str] = []
    out.append("// !$*UTF8*$!")
    out.append("{")
    out.append("\tarchiveVersion = 1;")
    out.append("\tclasses = {")
    out.append("\t};")
    out.append("\tobjectVersion = 56;")
    out.append("\tobjects = {")
    out.append("")

    # PBXBuildFile
    out.append("/* Begin PBXBuildFile section */")
    for rel in swift_rel:
        name = rel.split("/")[-1]
        out.append(f"\t\t{build_file(rel)} /* {name} in Sources */ = {{isa = PBXBuildFile; fileRef = {file_ref(rel)} /* {name} */; }};")
    if asset_catalog.exists():
        out.append(f"\t\t{build_file('Resources/Assets.xcassets')} /* Assets.xcassets in Resources */ = {{isa = PBXBuildFile; fileRef = {assets_ref_id} /* Assets.xcassets */; }};")
    if privacy_manifest.exists():
        out.append(f"\t\t{build_file('PrivacyInfo.xcprivacy')} /* PrivacyInfo.xcprivacy in Resources */ = {{isa = PBXBuildFile; fileRef = {file_ref('PrivacyInfo.xcprivacy')} /* PrivacyInfo.xcprivacy */; }};")
    for rel in audio_rel:
        name = rel.split("/")[-1]
        out.append(f"\t\t{build_file(rel)} /* {name} in Resources */ = {{isa = PBXBuildFile; fileRef = {file_ref(rel)} /* {name} */; }};")
    out.append("/* End PBXBuildFile section */")
    out.append("")

    # PBXFileReference
    out.append("/* Begin PBXFileReference section */")
    out.append(f"\t\t{product_ref_id} /* {PRODUCT_NAME}.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = {PRODUCT_NAME}.app; sourceTree = BUILT_PRODUCTS_DIR; }};")
    for rel in swift_rel:
        name = rel.split("/")[-1]
        out.append(f"\t\t{file_ref(rel)} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = {quote(name)}; sourceTree = \"<group>\"; }};")
    if asset_catalog.exists():
        out.append(f"\t\t{assets_ref_id} /* Assets.xcassets */ = {{isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = Assets.xcassets; sourceTree = \"<group>\"; }};")
    if privacy_manifest.exists():
        out.append(f"\t\t{file_ref('PrivacyInfo.xcprivacy')} /* PrivacyInfo.xcprivacy */ = {{isa = PBXFileReference; lastKnownFileType = text.xml; path = PrivacyInfo.xcprivacy; sourceTree = \"<group>\"; }};")
    for rel in audio_rel:
        name = rel.split("/")[-1]
        out.append(f"\t\t{file_ref(rel)} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = audio.m4a; path = {quote(name)}; sourceTree = \"<group>\"; }};")
    for path in reference_files:
        name = path.name
        out.append(f"\t\t{uid('ref:ReferenceImages/' + name)} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = image.png; path = {quote(name)}; sourceTree = \"<group>\"; }};")
    out.append("/* End PBXFileReference section */")
    out.append("")

    # PBXFrameworksBuildPhase
    out.append("/* Begin PBXFrameworksBuildPhase section */")
    out.append(f"\t\t{frameworks_phase_id} /* Frameworks */ = {{")
    out.append("\t\t\tisa = PBXFrameworksBuildPhase;")
    out.append("\t\t\tbuildActionMask = 2147483647;")
    out.append("\t\t\tfiles = (")
    out.append("\t\t\t);")
    out.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    out.append("\t\t};")
    out.append("/* End PBXFrameworksBuildPhase section */")
    out.append("")

    # PBXGroup
    out.append("/* Begin PBXGroup section */")
    out.append(f"\t\t{main_group_id} = {{")
    out.append("\t\t\tisa = PBXGroup;")
    out.append("\t\t\tchildren = (")
    out.append(f"\t\t\t\t{app_group_id} /* {PROJECT_NAME} */,")
    if reference_files:
        out.append(f"\t\t\t\t{reference_group_id} /* Reference Images */,")
    out.append(f"\t\t\t\t{products_group_id} /* Products */,")
    out.append("\t\t\t);")
    out.append("\t\t\tsourceTree = \"<group>\";")
    out.append("\t\t};")
    out.append(f"\t\t{products_group_id} /* Products */ = {{")
    out.append("\t\t\tisa = PBXGroup;")
    out.append("\t\t\tchildren = (")
    out.append(f"\t\t\t\t{product_ref_id} /* {PRODUCT_NAME}.app */,")
    out.append("\t\t\t);")
    out.append("\t\t\tname = Products;")
    out.append("\t\t\tsourceTree = \"<group>\";")
    out.append("\t\t};")
    if reference_files:
        out.append(f"\t\t{reference_group_id} /* Reference Images */ = {{")
        out.append("\t\t\tisa = PBXGroup;")
        out.append("\t\t\tchildren = (")
        for path in reference_files:
            out.append(f"\t\t\t\t{uid('ref:ReferenceImages/' + path.name)} /* {path.name} */,")
        out.append("\t\t\t);")
        out.append("\t\t\tpath = \"Reference Images\";")
        out.append("\t\t\tsourceTree = \"<group>\";")
        out.append("\t\t};")
    for directory in sorted(group_dirs, key=lambda d: (d.count("/"), d)):
        gid = group_id(directory)
        display = PROJECT_NAME if directory == "" else directory.split("/")[-1]
        out.append(f"\t\t{gid} /* {display} */ = {{")
        out.append("\t\t\tisa = PBXGroup;")
        out.append("\t\t\tchildren = (")
        for child in sorted(children_groups[directory], key=lambda d: d.lower()):
            out.append(f"\t\t\t\t{group_id(child)} /* {child.split('/')[-1]} */,")
        for rel in sorted(children_files[directory], key=lambda f: f.lower()):
            name = rel.split("/")[-1]
            out.append(f"\t\t\t\t{file_ref(rel)} /* {name} */,")
        if directory == "Resources" and asset_catalog.exists():
            out.append(f"\t\t\t\t{assets_ref_id} /* Assets.xcassets */,")
        if directory == "" and privacy_manifest.exists():
            out.append(f"\t\t\t\t{file_ref('PrivacyInfo.xcprivacy')} /* PrivacyInfo.xcprivacy */,")
        out.append("\t\t\t);")
        path_value = PROJECT_NAME if directory == "" else directory.split("/")[-1]
        out.append(f"\t\t\tpath = {quote(path_value)};")
        out.append(f"\t\t\tname = {quote(display)};")
        out.append("\t\t\tsourceTree = \"<group>\";")
        out.append("\t\t};")
    out.append("/* End PBXGroup section */")
    out.append("")

    # PBXNativeTarget
    out.append("/* Begin PBXNativeTarget section */")
    out.append(f"\t\t{target_id} /* {PROJECT_NAME} */ = {{")
    out.append("\t\t\tisa = PBXNativeTarget;")
    out.append(f"\t\t\tbuildConfigurationList = {target_config_list_id} /* Build configuration list for PBXNativeTarget \"{PROJECT_NAME}\" */;")
    out.append("\t\t\tbuildPhases = (")
    out.append(f"\t\t\t\t{sources_phase_id} /* Sources */,")
    out.append(f"\t\t\t\t{frameworks_phase_id} /* Frameworks */,")
    out.append(f"\t\t\t\t{resources_phase_id} /* Resources */,")
    out.append("\t\t\t);")
    out.append("\t\t\tbuildRules = (")
    out.append("\t\t\t);")
    out.append("\t\t\tdependencies = (")
    out.append("\t\t\t);")
    out.append(f"\t\t\tname = {PROJECT_NAME};")
    out.append(f"\t\t\tproductName = {PRODUCT_NAME};")
    out.append(f"\t\t\tproductReference = {product_ref_id} /* {PRODUCT_NAME}.app */;")
    out.append("\t\t\tproductType = \"com.apple.product-type.application\";")
    out.append("\t\t};")
    out.append("/* End PBXNativeTarget section */")
    out.append("")

    # PBXProject
    out.append("/* Begin PBXProject section */")
    out.append(f"\t\t{project_id} /* Project object */ = {{")
    out.append("\t\t\tisa = PBXProject;")
    out.append("\t\t\tattributes = {")
    out.append("\t\t\t\tBuildIndependentTargetsInParallel = 1;")
    out.append("\t\t\t\tLastSwiftUpdateCheck = 1600;")
    out.append("\t\t\t\tLastUpgradeCheck = 1600;")
    out.append("\t\t\t\tTargetAttributes = {")
    out.append(f"\t\t\t\t\t{target_id} = {{")
    out.append("\t\t\t\t\t\tCreatedOnToolsVersion = 16.0;")
    out.append("\t\t\t\t\t};")
    out.append("\t\t\t\t};")
    out.append("\t\t\t};")
    out.append(f"\t\t\tbuildConfigurationList = {project_config_list_id} /* Build configuration list for PBXProject \"{PROJECT_NAME}\" */;")
    out.append("\t\t\tcompatibilityVersion = \"Xcode 14.0\";")
    out.append("\t\t\tdevelopmentRegion = en;")
    out.append("\t\t\thasScannedForEncodings = 0;")
    out.append("\t\t\tknownRegions = (")
    out.append("\t\t\t\ten,")
    out.append("\t\t\t\tBase,")
    out.append("\t\t\t);")
    out.append(f"\t\t\tmainGroup = {main_group_id};")
    out.append(f"\t\t\tproductRefGroup = {products_group_id} /* Products */;")
    out.append("\t\t\tprojectDirPath = \"\";")
    out.append("\t\t\tprojectRoot = \"\";")
    out.append("\t\t\ttargets = (")
    out.append(f"\t\t\t\t{target_id} /* {PROJECT_NAME} */,")
    out.append("\t\t\t);")
    out.append("\t\t};")
    out.append("/* End PBXProject section */")
    out.append("")

    # PBXResourcesBuildPhase
    out.append("/* Begin PBXResourcesBuildPhase section */")
    out.append(f"\t\t{resources_phase_id} /* Resources */ = {{")
    out.append("\t\t\tisa = PBXResourcesBuildPhase;")
    out.append("\t\t\tbuildActionMask = 2147483647;")
    out.append("\t\t\tfiles = (")
    if asset_catalog.exists():
        out.append(f"\t\t\t\t{build_file('Resources/Assets.xcassets')} /* Assets.xcassets in Resources */,")
    if privacy_manifest.exists():
        out.append(f"\t\t\t\t{build_file('PrivacyInfo.xcprivacy')} /* PrivacyInfo.xcprivacy in Resources */,")
    for rel in audio_rel:
        name = rel.split("/")[-1]
        out.append(f"\t\t\t\t{build_file(rel)} /* {name} in Resources */,")
    out.append("\t\t\t);")
    out.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    out.append("\t\t};")
    out.append("/* End PBXResourcesBuildPhase section */")
    out.append("")

    # PBXSourcesBuildPhase
    out.append("/* Begin PBXSourcesBuildPhase section */")
    out.append(f"\t\t{sources_phase_id} /* Sources */ = {{")
    out.append("\t\t\tisa = PBXSourcesBuildPhase;")
    out.append("\t\t\tbuildActionMask = 2147483647;")
    out.append("\t\t\tfiles = (")
    for rel in swift_rel:
        name = rel.split("/")[-1]
        out.append(f"\t\t\t\t{build_file(rel)} /* {name} in Sources */,")
    out.append("\t\t\t);")
    out.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    out.append("\t\t};")
    out.append("/* End PBXSourcesBuildPhase section */")
    out.append("")

    # Build configurations
    project_common: dict[str, object] = {
        "ALWAYS_SEARCH_USER_PATHS": False,
        "ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS": True,
        "CLANG_ANALYZER_NONNULL": True,
        "CLANG_ANALYZER_NUMBER_OBJECT_CONVERSION": "YES_AGGRESSIVE",
        "CLANG_CXX_LANGUAGE_STANDARD": "gnu++20",
        "CLANG_ENABLE_MODULES": True,
        "CLANG_ENABLE_OBJC_ARC": True,
        "CLANG_ENABLE_OBJC_WEAK": True,
        "CLANG_WARN_BLOCK_CAPTURE_AUTORELEASING": True,
        "CLANG_WARN_BOOL_CONVERSION": True,
        "CLANG_WARN_COMMA": True,
        "CLANG_WARN_CONSTANT_CONVERSION": True,
        "CLANG_WARN_DEPRECATED_OBJC_IMPLEMENTATIONS": True,
        "CLANG_WARN_DIRECT_OBJC_ISA_USAGE": "YES_ERROR",
        "CLANG_WARN_DOCUMENTATION_COMMENTS": True,
        "CLANG_WARN_EMPTY_BODY": True,
        "CLANG_WARN_ENUM_CONVERSION": True,
        "CLANG_WARN_INFINITE_RECURSION": True,
        "CLANG_WARN_INT_CONVERSION": True,
        "CLANG_WARN_NON_LITERAL_NULL_CONVERSION": True,
        "CLANG_WARN_OBJC_IMPLICIT_RETAIN_SELF": True,
        "CLANG_WARN_OBJC_LITERAL_CONVERSION": True,
        "CLANG_WARN_OBJC_ROOT_CLASS": "YES_ERROR",
        "CLANG_WARN_QUOTED_INCLUDE_IN_FRAMEWORK_HEADER": True,
        "CLANG_WARN_RANGE_LOOP_ANALYSIS": True,
        "CLANG_WARN_STRICT_PROTOTYPES": True,
        "CLANG_WARN_SUSPICIOUS_MOVE": True,
        "CLANG_WARN_UNGUARDED_AVAILABILITY": "YES_AGGRESSIVE",
        "CLANG_WARN_UNREACHABLE_CODE": True,
        "CLANG_WARN__DUPLICATE_METHOD_MATCH": True,
        "COPY_PHASE_STRIP": False,
        "ENABLE_STRICT_OBJC_MSGSEND": True,
        "ENABLE_USER_SCRIPT_SANDBOXING": True,
        "GCC_C_LANGUAGE_STANDARD": "gnu17",
        "GCC_NO_COMMON_BLOCKS": True,
        "GCC_WARN_64_TO_32_BIT_CONVERSION": True,
        "GCC_WARN_ABOUT_RETURN_TYPE": "YES_ERROR",
        "GCC_WARN_UNDECLARED_SELECTOR": True,
        "GCC_WARN_UNINITIALIZED_AUTOS": "YES_AGGRESSIVE",
        "GCC_WARN_UNUSED_FUNCTION": True,
        "GCC_WARN_UNUSED_VARIABLE": True,
        "IPHONEOS_DEPLOYMENT_TARGET": "26.0",
        "LOCALIZATION_PREFERS_STRING_CATALOGS": True,
        "MTL_FAST_MATH": True,
        "SDKROOT": "iphoneos",
        "SWIFT_STRICT_CONCURRENCY": "minimal",
        "SWIFT_VERSION": "5.0",
    }
    project_debug = {
        **project_common,
        "DEBUG_INFORMATION_FORMAT": "dwarf",
        "ENABLE_TESTABILITY": True,
        "GCC_DYNAMIC_NO_PIC": False,
        "GCC_OPTIMIZATION_LEVEL": "0",
        "GCC_PREPROCESSOR_DEFINITIONS": ["DEBUG=1", "$(inherited)"],
        "MTL_ENABLE_DEBUG_INFO": "INCLUDE_SOURCE",
        "ONLY_ACTIVE_ARCH": True,
        "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG $(inherited)",
        "SWIFT_OPTIMIZATION_LEVEL": "-Onone",
    }
    project_release = {
        **project_common,
        "DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym",
        "ENABLE_NS_ASSERTIONS": False,
        "MTL_ENABLE_DEBUG_INFO": False,
        "SWIFT_COMPILATION_MODE": "wholemodule",
        "SWIFT_OPTIMIZATION_LEVEL": "-O",
        "VALIDATE_PRODUCT": True,
    }
    target_common: dict[str, object] = {
        "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
        "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor",
        "CODE_SIGN_STYLE": "Automatic",
        "CURRENT_PROJECT_VERSION": 1,
        "ENABLE_PREVIEWS": True,
        "GENERATE_INFOPLIST_FILE": True,
        "INFOPLIST_FILE": "kHzLite/Info.plist",
        "INFOPLIST_KEY_CFBundleDisplayName": "Stash",
        "INFOPLIST_KEY_CADisableMinimumFrameDurationOnPhone": True,
        "INFOPLIST_KEY_LSApplicationCategoryType": "public.app-category.music",
        "INFOPLIST_KEY_NSAppleMusicUsageDescription": "Stash reads your Apple Music library so you can browse and play your own songs, albums, artists and playlists.",
        "INFOPLIST_KEY_NSMotionUsageDescription": "Stash uses device motion for a subtle parallax effect on the Now Playing artwork.",
        "INFOPLIST_KEY_UIApplicationSceneManifest_Generation": True,
        "INFOPLIST_KEY_UISupportedInterfaceOrientations_iPad": "UIInterfaceOrientationPortrait UIInterfaceOrientationPortraitUpsideDown UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight",
        "INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone": "UIInterfaceOrientationPortrait",
        "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks"],
        "MARKETING_VERSION": "1.0",
        "PRODUCT_BUNDLE_IDENTIFIER": BUNDLE_ID,
        "PRODUCT_NAME": PRODUCT_NAME,
        "SWIFT_EMIT_LOC_STRINGS": True,
        "TARGETED_DEVICE_FAMILY": "1,2",
    }

    out.append("/* Begin XCBuildConfiguration section */")
    for cid, name, settings in (
        (project_debug_id, "Debug", project_debug),
        (project_release_id, "Release", project_release),
        (target_debug_id, "Debug", target_common),
        (target_release_id, "Release", target_common),
    ):
        out.append(f"\t\t{cid} /* {name} */ = {{")
        out.append("\t\t\tisa = XCBuildConfiguration;")
        out.append("\t\t\tbuildSettings = {")
        out.append(settings_block(settings))
        out.append("\t\t\t};")
        out.append(f"\t\t\tname = {name};")
        out.append("\t\t};")
    out.append("/* End XCBuildConfiguration section */")
    out.append("")

    # XCConfigurationList
    out.append("/* Begin XCConfigurationList section */")
    for lid, label, debug_id, release_id in (
        (project_config_list_id, f'Build configuration list for PBXProject "{PROJECT_NAME}"', project_debug_id, project_release_id),
        (target_config_list_id, f'Build configuration list for PBXNativeTarget "{PROJECT_NAME}"', target_debug_id, target_release_id),
    ):
        out.append(f"\t\t{lid} /* {label} */ = {{")
        out.append("\t\t\tisa = XCConfigurationList;")
        out.append("\t\t\tbuildConfigurations = (")
        out.append(f"\t\t\t\t{debug_id} /* Debug */,")
        out.append(f"\t\t\t\t{release_id} /* Release */,")
        out.append("\t\t\t);")
        out.append("\t\t\tdefaultConfigurationIsVisible = 0;")
        out.append("\t\t\tdefaultConfigurationName = Release;")
        out.append("\t\t};")
    out.append("/* End XCConfigurationList section */")
    out.append("\t};")
    out.append(f"\trootObject = {project_id} /* Project object */;")
    out.append("}")
    out.append("")

    PROJECT_DIR.mkdir(parents=True, exist_ok=True)
    (PROJECT_DIR / "project.pbxproj").write_text("\n".join(out), encoding="utf-8", newline="\n")

    # Shared scheme
    scheme_dir = PROJECT_DIR / "xcshareddata" / "xcschemes"
    scheme_dir.mkdir(parents=True, exist_ok=True)
    scheme = f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme
   LastUpgradeVersion = "1600"
   version = "1.7">
   <BuildAction
      parallelizeBuildables = "YES"
      buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "YES"
            buildForProfiling = "YES"
            buildForArchiving = "YES"
            buildForAnalyzing = "YES">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{target_id}"
               BuildableName = "{PRODUCT_NAME}.app"
               BlueprintName = "{PROJECT_NAME}"
               ReferencedContainer = "container:{PROJECT_NAME}.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      shouldUseLaunchSchemeArgsEnv = "YES"
      shouldAutocreateTestPlan = "YES">
      <Testables>
      </Testables>
   </TestAction>
   <LaunchAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      launchStyle = "0"
      useCustomWorkingDirectory = "NO"
      ignoresPersistentStateOnLaunch = "NO"
      debugDocumentVersioning = "YES"
      debugServiceExtension = "internal"
      allowLocationSimulation = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{target_id}"
            BuildableName = "{PRODUCT_NAME}.app"
            BlueprintName = "{PROJECT_NAME}"
            ReferencedContainer = "container:{PROJECT_NAME}.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction
      buildConfiguration = "Release"
      shouldUseLaunchSchemeArgsEnv = "YES"
      savedToolIdentifier = ""
      useCustomWorkingDirectory = "NO"
      debugDocumentVersioning = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{target_id}"
            BuildableName = "{PRODUCT_NAME}.app"
            BlueprintName = "{PROJECT_NAME}"
            ReferencedContainer = "container:{PROJECT_NAME}.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction
      buildConfiguration = "Debug">
   </AnalyzeAction>
   <ArchiveAction
      buildConfiguration = "Release"
      revealArchiveInOrganizer = "YES">
   </ArchiveAction>
</Scheme>
'''
    (scheme_dir / f"{PROJECT_NAME}.xcscheme").write_text(scheme, encoding="utf-8", newline="\n")

    # Workspace metadata so the project opens cleanly from a fresh checkout.
    workspace_dir = PROJECT_DIR / "project.xcworkspace"
    workspace_dir.mkdir(parents=True, exist_ok=True)
    (workspace_dir / "contents.xcworkspacedata").write_text(
        '<?xml version="1.0" encoding="UTF-8"?>\n<Workspace\n   version = "1.0">\n   <FileRef\n      location = "self:">\n   </FileRef>\n</Workspace>\n',
        encoding="utf-8",
        newline="\n",
    )

    print(
        f"Generated {PROJECT_DIR.name}: {len(swift_rel)} Swift files, "
        f"{len(audio_rel)} audio files, asset catalog, shared scheme."
    )


if __name__ == "__main__":
    main()
