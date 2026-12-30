"""Generate the GCSE2MED Xcode project. No CocoaPods, no packages: plain SwiftUI.

Run after adding or removing a Swift file:

    python3 apps/ios/generate_project.py

The generated project is committed, so you only need this when files change.
"""
from pathlib import Path
import hashlib

root = Path(__file__).resolve().parent
app = root / "GCSE2MED"
project = root / "GCSE2MED.xcodeproj"
project.mkdir(exist_ok=True)

BUNDLE_ID = "uk.gcse2med.app"
VERSION = "1.0.0"
BUILD = "1"


def ident(value):
    return hashlib.sha1(value.encode()).hexdigest()[:24].upper()


files = sorted(app.glob("*.swift"))
fonts = sorted((app / "Fonts").glob("*.ttf"))
secrets = app / "Secrets.xcconfig"
has_secrets = secrets.exists()

lines = ["// !$*UTF8*$!", "{", "archiveVersion = 1;", "classes = {};", "objectVersion = 56;", "objects = {"]


def obj(key, content):
    lines.append(f"{ident(key)} = {{ {content} }};")


for f in files:
    obj("build:" + f.name, f'isa = PBXBuildFile; fileRef = {ident("file:" + f.name)};')
    obj("file:" + f.name, f'isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = "{f.name}"; sourceTree = "<group>";')

for f in fonts:
    obj("fontbuild:" + f.name, f'isa = PBXBuildFile; fileRef = {ident("font:" + f.name)};')
    obj("font:" + f.name, f'isa = PBXFileReference; lastKnownFileType = file; path = "{f.name}"; sourceTree = "<group>";')
obj("fontgroup", f'isa = PBXGroup; children = ({",".join(ident("font:" + f.name) for f in fonts)},); path = Fonts; sourceTree = "<group>";')

obj("product", "isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = GCSE2MED.app; sourceTree = BUILT_PRODUCTS_DIR;")
obj("assets", 'isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = Assets.xcassets; sourceTree = "<group>";')
obj("assetbuild", f'isa = PBXBuildFile; fileRef = {ident("assets")};')
obj("privacy", 'isa = PBXFileReference; lastKnownFileType = text.xml; path = PrivacyInfo.xcprivacy; sourceTree = "<group>";')
obj("privacybuild", f'isa = PBXBuildFile; fileRef = {ident("privacy")};')
obj("infoplist", 'isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = "<group>";')
obj("secretsexample", 'isa = PBXFileReference; lastKnownFileType = text.xcconfig; path = "Secrets.example.xcconfig"; sourceTree = "<group>";')
# Flashcard diagrams: a folder reference, copied into the app as CardImages/.
obj("cardimages", 'isa = PBXFileReference; lastKnownFileType = folder; path = CardImages; sourceTree = "<group>";')
obj("cardimagesbuild", f'isa = PBXBuildFile; fileRef = {ident("cardimages")};')
# Summary sheets, past paper topics and spec checklists, copied in as StudyFiles/.
obj("studyfiles", 'isa = PBXFileReference; lastKnownFileType = folder; path = StudyFiles; sourceTree = "<group>";')
obj("studyfilesbuild", f'isa = PBXBuildFile; fileRef = {ident("studyfiles")};')

children = [ident("file:" + f.name) for f in files] + [ident("fontgroup"), ident("assets"), ident("cardimages"), ident("studyfiles"), ident("privacy"), ident("infoplist"), ident("secretsexample")]
if has_secrets:
    obj("secrets", 'isa = PBXFileReference; lastKnownFileType = text.xcconfig; path = "Secrets.xcconfig"; sourceTree = "<group>";')
    children.append(ident("secrets"))

obj("sourcegroup", f'isa = PBXGroup; children = ({",".join(children)},); path = GCSE2MED; sourceTree = "<group>";')
obj("productgroup", f'isa = PBXGroup; children = ({ident("product")},); name = Products; sourceTree = "<group>";')
obj("rootgroup", f'isa = PBXGroup; children = ({ident("sourcegroup")},{ident("productgroup")},); sourceTree = "<group>";')

obj("sources", f'isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = ({",".join(ident("build:" + f.name) for f in files)},); runOnlyForDeploymentPostprocessing = 0;')
obj("frameworks", "isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0;")
resources = [ident("assetbuild"), ident("cardimagesbuild"), ident("studyfilesbuild"), ident("privacybuild")] + [ident("fontbuild:" + f.name) for f in fonts]
obj("resources", f'isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = ({",".join(resources)},); runOnlyForDeploymentPostprocessing = 0;')

# Debug builds carry the content seed so Developer preview runs with no backend.
# Release builds skip it (the script copies nothing outside Debug).
seeds = sorted((root.parent / "api" / "seed").glob("*.sql"))
seed_in = ",".join(f'"$(SRCROOT)/../api/seed/{f.name}"' for f in seeds)
seed_out = ",".join(f'"$(TARGET_BUILD_DIR)/$(UNLOCALIZED_RESOURCES_FOLDER_PATH)/PreviewContent/{f.name}"' for f in seeds)
script = (
    'dest=\\"$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/PreviewContent\\"\\n'
    'if [ \\"$CONFIGURATION\\" = \\"Debug\\" ]; then\\n'
    '  mkdir -p \\"$dest\\"\\n'
    '  cp \\"$SRCROOT\\"/../api/seed/*.sql \\"$dest\\"/\\n'
    'else\\n'
    '  rm -rf \\"$dest\\"\\n'
    'fi\\n'
)
obj("previewcontent", f'isa = PBXShellScriptBuildPhase; buildActionMask = 2147483647; files = (); inputPaths = ({seed_in},); name = "Copy preview content (Debug only)"; outputPaths = ({seed_out},); runOnlyForDeploymentPostprocessing = 0; shellPath = /bin/sh; shellScript = "{script}";')

for scope in ["project", "target"]:
    for config in ["Debug", "Release"]:
        s = "CLANG_ENABLE_MODULES = YES; SDKROOT = iphoneos; IPHONEOS_DEPLOYMENT_TARGET = 17.0; SWIFT_VERSION = 5.0; ENABLE_USER_SCRIPT_SANDBOXING = YES;"
        if scope == "target":
            s += (
                " ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon; ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;"
                f' PRODUCT_NAME = GCSE2MED; PRODUCT_BUNDLE_IDENTIFIER = {BUNDLE_ID}; TARGETED_DEVICE_FAMILY = "1,2";'
                " GENERATE_INFOPLIST_FILE = YES; INFOPLIST_FILE = GCSE2MED/Info.plist; INFOPLIST_KEY_CFBundleDisplayName = GCSE2MED;"
                ' INFOPLIST_KEY_LSApplicationCategoryType = "public.app-category.education";'
                " INFOPLIST_KEY_UIApplicationSceneManifest_Generation = YES; INFOPLIST_KEY_UIApplicationSupportsIndirectInputEvents = YES;"
                " INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone = UIInterfaceOrientationPortrait;"
                ' INFOPLIST_KEY_UISupportedInterfaceOrientations_iPad = "UIInterfaceOrientationPortrait UIInterfaceOrientationPortraitUpsideDown UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight";'
                f" CURRENT_PROJECT_VERSION = {BUILD}; MARKETING_VERSION = {VERSION}; CODE_SIGN_STYLE = Automatic;"
                ' LD_RUNPATH_SEARCH_PATHS = ("$(inherited)", "@executable_path/Frameworks"); SWIFT_EMIT_LOC_STRINGS = YES;'
            )
        if config == "Debug":
            s += ' ONLY_ACTIVE_ARCH = YES; SWIFT_OPTIMIZATION_LEVEL = "-Onone"; DEBUG_INFORMATION_FORMAT = dwarf; SWIFT_ACTIVE_COMPILATION_CONDITIONS = DEBUG; ENABLE_TESTABILITY = YES;'
        else:
            s += ' SWIFT_OPTIMIZATION_LEVEL = "-O"; DEBUG_INFORMATION_FORMAT = "dwarf-with-dsym"; SWIFT_COMPILATION_MODE = wholemodule;'
        base = f"baseConfigurationReference = {ident('secrets')}; " if (scope == "target" and has_secrets) else ""
        obj(scope + config, f"isa = XCBuildConfiguration; {base}buildSettings = {{ {s} }}; name = {config};")
    obj(scope + "configs", f"isa = XCConfigurationList; buildConfigurations = ({ident(scope + 'Debug')},{ident(scope + 'Release')},); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;")

obj(
    "target",
    f'isa = PBXNativeTarget; buildConfigurationList = {ident("targetconfigs")}; buildPhases = ({ident("sources")},{ident("frameworks")},{ident("resources")},{ident("previewcontent")},); buildRules = (); dependencies = (); name = GCSE2MED; productName = GCSE2MED; productReference = {ident("product")}; productType = "com.apple.product-type.application";',
)
obj(
    "project",
    f'isa = PBXProject; attributes = {{ BuildIndependentTargetsInParallel = YES; LastSwiftUpdateCheck = 2720; LastUpgradeCheck = 2720; }}; buildConfigurationList = {ident("projectconfigs")}; compatibilityVersion = "Xcode 14.0"; developmentRegion = en; hasScannedForEncodings = 0; knownRegions = (en,Base,); mainGroup = {ident("rootgroup")}; productRefGroup = {ident("productgroup")}; projectDirPath = ""; projectRoot = ""; targets = ({ident("target")},);',
)

lines += ["};", f'rootObject = {ident("project")};', "}"]
(project / "project.pbxproj").write_text("\n".join(lines) + "\n")

schemes = project / "xcshareddata/xcschemes"
schemes.mkdir(parents=True, exist_ok=True)
ref = f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{ident("target")}" BuildableName="GCSE2MED.app" BlueprintName="GCSE2MED" ReferencedContainer="container:GCSE2MED.xcodeproj"/>'
(schemes / "GCSE2MED.xcscheme").write_text(
    f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="2720" version="1.7">
 <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{ref}</BuildActionEntry></BuildActionEntries></BuildAction>
 <TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES"><Testables></Testables></TestAction>
 <LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0">{ref}</BuildableProductRunnable></LaunchAction>
 <ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"><BuildableProductRunnable runnableDebuggingMode="0">{ref}</BuildableProductRunnable></ProfileAction>
 <AnalyzeAction buildConfiguration="Debug"/><ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>
'''
)
print(f"Generated {project.relative_to(root.parent.parent)} ({len(files)} Swift files, {len(fonts)} fonts{', with Secrets.xcconfig' if has_secrets else ', no Secrets.xcconfig yet'})")
