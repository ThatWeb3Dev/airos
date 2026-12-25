#!/usr/bin/env python3
"""Writes AirOS.xcodeproj. The project uses folder references that follow the file system (Xcode 16 and later),
so new Swift files are picked up without editing the project."""
import hashlib, os
R = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
I = lambda n: hashlib.md5(n.encode()).hexdigest()[:24].upper()
folders = ["App", "Core", "Stage", "System", "Tracking", "UI"]
def q(v): return '"' + v.replace('"', '\\"') + '"'
def settings(d): return "{ " + " ".join(f"{k} = {q(v)};" for k, v in sorted(d.items())) + " }"
O = []
def obj(name, body): O.append(f"\t\t{I(name)} /* {name} */ = {{{body}}};")
common = dict(MACOSX_DEPLOYMENT_TARGET="14.0", SDKROOT="macosx", SWIFT_VERSION="5.0", ALWAYS_SEARCH_USER_PATHS="NO", CLANG_ENABLE_MODULES="YES", MARKETING_VERSION="1.0", CURRENT_PROJECT_VERSION="1", ENABLE_USER_SCRIPT_SANDBOXING="YES", COPY_PHASE_STRIP="NO", GCC_WARN_UNUSED_VARIABLE="YES")
debug = dict(common, SWIFT_OPTIMIZATION_LEVEL="-Onone", SWIFT_ACTIVE_COMPILATION_CONDITIONS="DEBUG", ONLY_ACTIVE_ARCH="YES", ENABLE_TESTABILITY="YES", DEBUG_INFORMATION_FORMAT="dwarf")
release = dict(common, SWIFT_COMPILATION_MODE="wholemodule", SWIFT_OPTIMIZATION_LEVEL="-O", DEBUG_INFORMATION_FORMAT="dwarf-with-dsym")
app = dict(PRODUCT_NAME="AirOS", PRODUCT_BUNDLE_IDENTIFIER="com.airos.app", INFOPLIST_FILE="AirOS/Resources/Info.plist", GENERATE_INFOPLIST_FILE="NO", CODE_SIGN_ENTITLEMENTS="AirOS/Resources/AirOS.entitlements", CODE_SIGN_STYLE="Automatic", CODE_SIGN_IDENTITY="-", ENABLE_HARDENED_RUNTIME="YES", ENABLE_APP_SANDBOX="NO", ASSETCATALOG_COMPILER_APPICON_NAME="AppIcon", COMBINE_HIDPI_IMAGES="YES", LD_RUNPATH_SEARCH_PATHS="$(inherited) @executable_path/../Frameworks", SWIFT_EMIT_LOC_STRINGS="NO")
test = dict(PRODUCT_NAME="AirOSTests", PRODUCT_BUNDLE_IDENTIFIER="com.airos.app.tests", GENERATE_INFOPLIST_FILE="YES", CODE_SIGN_STYLE="Automatic", CODE_SIGN_IDENTITY="-", LD_RUNPATH_SEARCH_PATHS="$(inherited) @loader_path/../Frameworks")
for owner, d, r in (("project", debug, release), ("AirOS", app, app), ("AirOSTests", test, test)):
    obj(owner + " Debug", f"isa = XCBuildConfiguration; buildSettings = {settings(d)}; name = Debug; ")
    obj(owner + " Release", f"isa = XCBuildConfiguration; buildSettings = {settings(r)}; name = Release; ")
    obj(owner + " configurations", f"isa = XCConfigurationList; buildConfigurations = ({I(owner + ' Debug')}, {I(owner + ' Release')}, ); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; ")
for f in folders: obj("folder " + f, f"isa = PBXFileSystemSynchronizedRootGroup; path = {f}; sourceTree = \"<group>\"; ")
obj("folder AirOSTests", 'isa = PBXFileSystemSynchronizedRootGroup; path = AirOSTests; sourceTree = "<group>"; ')
for n, t in (("Assets.xcassets", "folder.assetcatalog"), ("Info.plist", "text.plist.xml"), ("AirOS.entitlements", "text.plist.entitlements")): obj(n, f'isa = PBXFileReference; lastKnownFileType = {t}; path = {n}; sourceTree = "<group>"; ')
for n in ("README.md", "GESTURES.md", "TROUBLESHOOTING.md"): obj(n, f'isa = PBXFileReference; lastKnownFileType = net.daringfireball.markdown; path = {n}; sourceTree = "<group>"; ')
obj("AirOS.app", 'isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = AirOS.app; sourceTree = BUILT_PRODUCTS_DIR; ')
obj("AirOSTests.xctest", 'isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = AirOSTests.xctest; sourceTree = BUILT_PRODUCTS_DIR; ')
obj("Assets in Resources", f"isa = PBXBuildFile; fileRef = {I('Assets.xcassets')}; ")
group = lambda name, kids, path=None: obj(name, f"isa = PBXGroup; children = ({''.join(I(k) + ', ' for k in kids)}); " + (f"path = {path}; " if path else "") + f'sourceTree = "<group>"; ' + ("" if path or name == "main group" else f"name = {name}; "))
group("Resources", ["Assets.xcassets", "Info.plist", "AirOS.entitlements"], "Resources")
group("AirOS sources", ["folder " + f for f in folders] + ["Resources"], "AirOS")
group("Products", ["AirOS.app", "AirOSTests.xctest"])
group("main group", ["README.md", "GESTURES.md", "TROUBLESHOOTING.md", "AirOS sources", "folder AirOSTests", "Products"])
def phases(t, res):
    obj(t + " Sources", "isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0; ")
    obj(t + " Frameworks", "isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0; ")
    obj(t + " Resources phase", f"isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = ({res}); runOnlyForDeploymentPostprocessing = 0; ")
    return f"{I(t + ' Sources')}, {I(t + ' Frameworks')}, {I(t + ' Resources phase')}, "
def target(t, res, fs, product, kind):
    p = phases(t, res)
    obj("target " + t, f"isa = PBXNativeTarget; buildConfigurationList = {I(t + ' configurations')}; buildPhases = ({p}); buildRules = (); dependencies = (); fileSystemSynchronizedGroups = ({''.join(I('folder ' + f) + ', ' for f in fs)}); name = {t}; productName = {t}; productReference = {I(product)}; productType = \"{kind}\"; ")
target("AirOS", I("Assets in Resources") + ", ", folders, "AirOS.app", "com.apple.product-type.application")
target("AirOSTests", "", ["Core", "AirOSTests"], "AirOSTests.xctest", "com.apple.product-type.bundle.unit-test")
obj("project", f"isa = PBXProject; attributes = {{ BuildIndependentTargetsInParallel = 1; LastSwiftUpdateCheck = 1640; LastUpgradeCheck = 1640; }}; buildConfigurationList = {I('project configurations')}; developmentRegion = en; hasScannedForEncodings = 0; knownRegions = (en, Base, ); mainGroup = {I('main group')}; preferredProjectObjectVersion = 77; productRefGroup = {I('Products')}; projectDirPath = \"\"; projectRoot = \"\"; targets = ({I('target AirOS')}, {I('target AirOSTests')}, ); ")
P = os.path.join(R, "AirOS.xcodeproj"); os.makedirs(P + "/xcshareddata/xcschemes", exist_ok=True)
open(P + "/project.pbxproj", "w").write("// !$*UTF8*$!\n{\n\tarchiveVersion = 1;\n\tclasses = {};\n\tobjectVersion = 77;\n\tobjects = {\n" + "\n".join(O) + f"\n\t}};\n\trootObject = {I('project')};\n}}\n")
ref = lambda t, p: f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{I("target " + t)}" BuildableName="{p}" BlueprintName="{t}" ReferencedContainer="container:AirOS.xcodeproj"/>'
A, T = ref("AirOS", "AirOS.app"), ref("AirOSTests", "AirOSTests.xctest")
open(P + "/xcshareddata/xcschemes/AirOS.xcscheme", "w").write(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="1640" version="1.7">
<BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{A}</BuildActionEntry></BuildActionEntries></BuildAction>
<TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES"><Testables><TestableReference skipped="NO">{T}</TestableReference></Testables></TestAction>
<LaunchAction buildConfiguration="Release" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" allowLocationSimulation="NO"><BuildableProductRunnable runnableDebuggingMode="0">{A}</BuildableProductRunnable></LaunchAction>
<ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"><BuildableProductRunnable runnableDebuggingMode="0">{A}</BuildableProductRunnable></ProfileAction>
<AnalyzeAction buildConfiguration="Debug"/><ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>
''')
