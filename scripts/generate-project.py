#!/usr/bin/env python3
"""Generate the Xcode project skeleton: targets, build settings, package links and the shared scheme.

Every target reads its sources from a folder synchronized group (Xcode 16+), so the project never lists a
Swift file. Adding, removing or moving Swift files leaves project.pbxproj untouched; only a new target,
build setting or a non-Swift exception changes it.
"""
from pathlib import Path
import hashlib
import json

root = Path(__file__).resolve().parents[1]
project = root / "Yubai.xcodeproj"
project.mkdir(exist_ok=True)
objects = {}
def ident(name): return hashlib.sha1(name.encode()).hexdigest()[:24].upper()
def add(name, value):
    key = ident(name); objects[key] = value; return key
def quote(value): return json.dumps(str(value), ensure_ascii=False)
def plist_list(values): return "".join(f"{value}," for value in values)
def documents(folder):
    """Agent docs live next to the code they describe; keep them out of every bundle."""
    base = root / folder
    return sorted(path.relative_to(base).as_posix() for path in base.rglob("*.md"))

# Files the build reads by path. They live under Config/, outside every synchronized folder, so no target
# copies them as resources.
config_ref = add("icloud-config", 'isa = PBXFileReference; lastKnownFileType = text.xcconfig; path = Config/iCloud.xcconfig; sourceTree = "<group>";')
signing_ref = add("signing-config", 'isa = PBXFileReference; lastKnownFileType = text.xcconfig; path = Config/Signing.xcconfig; sourceTree = "<group>";')
widget_config = add("widgets-config", 'isa = PBXFileReference; lastKnownFileType = text.xcconfig; path = Config/Widgets.xcconfig; sourceTree = "<group>";')
app_group_config = add("app-group-config", 'isa = PBXFileReference; lastKnownFileType = text.xcconfig; path = Config/AppGroup.xcconfig; sourceTree = "<group>";')
config_files = []
for path, kind in [("Config/App/Info.plist", "text.plist.xml"), ("Config/App/Yubai-iCloud.entitlements", "text.plist.entitlements"),
                   ("Config/App/Yubai-AppGroup.entitlements", "text.plist.entitlements"),
                   ("Config/App/Yubai-iCloud-AppGroup.entitlements", "text.plist.entitlements"),
                   ("Config/Widgets/Info.plist", "text.plist.xml"), ("Config/Widgets/YubaiWidgets.entitlements", "text.plist.entitlements")]:
    config_files.append(add("config-file:" + path, f'isa = PBXFileReference; lastKnownFileType = {kind}; path = {quote(path)}; sourceTree = "<group>";'))

product = add("product", 'isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = Yubai.app; sourceTree = BUILT_PRODUCTS_DIR;')
ui_product = add("ui-test-product", 'isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = YubaiUITests.xctest; sourceTree = BUILT_PRODUCTS_DIR;')
core_test_product = add("core-test-product", 'isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = YubaiCoreTests.xctest; sourceTree = BUILT_PRODUCTS_DIR;')
snapshot_product = add("snapshot-product", 'isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = YubaiDesignSystemTests.xctest; sourceTree = BUILT_PRODUCTS_DIR;')
widget_product = add("widget-product", 'isa = PBXFileReference; explicitFileType = "wrapper.app-extension"; includeInIndex = 0; path = YubaiWidgets.appex; sourceTree = BUILT_PRODUCTS_DIR;')
products = add("products", f'isa = PBXGroup; children = ({plist_list([product, widget_product, snapshot_product, core_test_product, ui_product])}); name = Products; sourceTree = "<group>";')

def phase(name, isa, files=()):
    return add(name, f'isa = {isa}; buildActionMask = 2147483647; files = ({plist_list(files)}); runOnlyForDeploymentPostprocessing = 0;')

def synced_group(name, path, target_name, exceptions=(), folders=()):
    """One folder synchronized with one target. `exceptions` stay out of that target; `folders` are copied whole."""
    exception_ids = []
    if exceptions:
        exception_ids.append(add(name + "-exceptions", f'isa = PBXFileSystemSynchronizedBuildFileExceptionSet; membershipExceptions = ({plist_list(quote(e) for e in exceptions)}); target = {ident(target_name)};'))
    return add(name, f'isa = PBXFileSystemSynchronizedRootGroup; exceptions = ({plist_list(exception_ids)}); explicitFileTypes = {{}}; explicitFolders = ({plist_list(quote(f) for f in folders)}); path = {quote(path)}; sourceTree = "<group>";')

app_folder = synced_group("app-group", "Sources/YubaiApp", "target", documents("Sources/YubaiApp"))
widget_folder = synced_group("widgets-group", "Sources/YubaiWidgets", "widget-target", documents("Sources/YubaiWidgets"))
ui_folder = synced_group("ui-test-group", "Tests/YubaiUITests", "ui-target", documents("Tests/YubaiUITests"))
# Fixtures keeps its folder in the bundle: tests look files up under the "Fixtures" subdirectory, as `swift test` does.
core_test_folder = synced_group("core-test-group", "Tests/YubaiCoreTests", "core-test-target", documents("Tests/YubaiCoreTests"), ["Fixtures"])
# Reference images are read from the source tree by SnapshotTesting; they never ship in the test bundle.
snapshot_folder = synced_group("snapshot-group", "Tests/YubaiDesignSystemTests", "snapshot-target", ["__Snapshots__"] + documents("Tests/YubaiDesignSystemTests"))
group = add("root-group", f'isa = PBXGroup; children = ({plist_list([app_folder, widget_folder, core_test_folder, snapshot_folder, ui_folder, config_ref, signing_ref, widget_config, app_group_config, *config_files, products])}); sourceTree = "<group>";')

package = add("package", 'isa = XCLocalSwiftPackageReference; relativePath = .;')
snapshot_package = add("snapshot-package", 'isa = XCRemoteSwiftPackageReference; repositoryURL = "https://github.com/pointfreeco/swift-snapshot-testing"; requirement = {kind = exactVersion; version = 1.19.6;};')
def package_product(name, product_name, source=None):
    dependency = add(name, f'isa = XCSwiftPackageProductDependency; package = {source or package}; productName = {product_name};')
    return dependency

# App: links every shared package product once. YubaiWidgetSupport (snapshot bridge + control intents) is a
# package product, so no App source file is compiled into another target.
dependency = package_product("core-dependency", "YubaiCore")
design_dependency = package_product("design-system-dependency", "YubaiDesignSystem")
widget_support_dependency = package_product("widget-support-dependency", "YubaiWidgetSupport")
watchdog_dependency = package_product("watchdog-dependency", "CUITestWatchdog")
app_links = [add(link, f'isa = PBXBuildFile; productRef = {ref};') for link, ref in [
    ("core-link", dependency), ("design-system-link", design_dependency),
    ("widget-support-link", widget_support_dependency), ("watchdog-link", watchdog_dependency)]]
sources = phase("sources", "PBXSourcesBuildPhase")
frameworks = phase("frameworks", "PBXFrameworksBuildPhase", app_links)
resources = phase("resources", "PBXResourcesBuildPhase")
settings = '''ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
    CODE_SIGN_STYLE = Automatic;
    CURRENT_PROJECT_VERSION = 1;
    GENERATE_INFOPLIST_FILE = NO;
    INFOPLIST_FILE = Config/App/Info.plist;
    IPHONEOS_DEPLOYMENT_TARGET = 26.0;
    MARKETING_VERSION = 2.0.0;
    PRODUCT_BUNDLE_IDENTIFIER = app.yubai.personal;
    PRODUCT_NAME = Yubai;
    SDKROOT = iphoneos;
    SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
    SUPPORTS_MACCATALYST = NO;
    SWIFT_VERSION = 5.0;
    TARGETED_DEVICE_FAMILY = "1,2";
    LD_RUNPATH_SEARCH_PATHS = ("$(inherited)", "@executable_path/Frameworks");
'''
configs = []
for name in ["Debug", "Release"]:
    optimization = '-Onone' if name == 'Debug' else '-O'
    configs.append(add("target-config:" + name, f'isa = XCBuildConfiguration; baseConfigurationReference = {config_ref}; buildSettings = {{{settings} ONLY_ACTIVE_ARCH = {"YES" if name == "Debug" else "NO"}; SWIFT_ACTIVE_COMPILATION_CONDITIONS = {quote("$(inherited) DEBUG" if name == "Debug" else "$(inherited)")}; SWIFT_OPTIMIZATION_LEVEL = {quote(optimization)}; DEBUG_INFORMATION_FORMAT = "dwarf-with-dsym"; }}; name = {name};'))
config_list = add("target-configs", f'isa = XCConfigurationList; buildConfigurations = ({plist_list(configs)}); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')

project_configs = [add("project-config:" + name, f'isa = XCBuildConfiguration; buildSettings = {{CLANG_ENABLE_MODULES = YES; SWIFT_VERSION = 5.0; ENABLE_USER_SCRIPT_SANDBOXING = YES; ENABLE_TESTABILITY = {"YES" if name == "Debug" else "NO"};}}; name = {name};') for name in ['Debug', 'Release']]
project_config_list = add("project-configs", f'isa = XCConfigurationList; buildConfigurations = ({plist_list(project_configs)}); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')
project_id = ident("project")
target = ident("target")
ui_target = ident("ui-target")
core_test_target = ident("core-test-target")
snapshot_target = ident("snapshot-target")
widget_target = ident("widget-target")

def test_configs(prefix, bundle_id, extra=""):
    return [add(f"{prefix}:{name}", f'''isa = XCBuildConfiguration; baseConfigurationReference = {signing_ref}; name = {name}; buildSettings = {{
{extra}CODE_SIGN_STYLE = Automatic; GENERATE_INFOPLIST_FILE = YES; IPHONEOS_DEPLOYMENT_TARGET = 26.0;
PRODUCT_BUNDLE_IDENTIFIER = {bundle_id}; PRODUCT_NAME = "$(TARGET_NAME)";
SDKROOT = iphoneos; SUPPORTED_PLATFORMS = "iphoneos iphonesimulator"; SWIFT_VERSION = 5.0;
{"" if prefix == "ui-config" else f'SWIFT_ACTIVE_COMPILATION_CONDITIONS = {quote("DEBUG" if name == "Debug" else "")};{chr(10)}'}TARGETED_DEVICE_FAMILY = "1,2"; {"TEST_TARGET_NAME = Yubai; " if prefix == "ui-config" else ""}ONLY_ACTIVE_ARCH = YES;
{'LD_RUNPATH_SEARCH_PATHS = ("$(inherited)", "@executable_path/Frameworks", "@loader_path/Frameworks");' + chr(10) if prefix == "snapshot-config" else ""}}};''') for name in ["Debug", "Release"]]

def host_dependency(name):
    proxy = add(name + "-proxy", f'isa = PBXContainerItemProxy; containerPortal = {project_id}; proxyType = 1; remoteGlobalIDString = {target}; remoteInfo = Yubai;')
    return add(name + "-dependency", f'isa = PBXTargetDependency; target = {target}; targetProxy = {proxy};')

# UI tests drive the installed app; they share no source and link nothing.
ui_sources = phase("ui-test-sources", "PBXSourcesBuildPhase")
ui_frameworks = phase("ui-test-frameworks", "PBXFrameworksBuildPhase")
ui_dependency = host_dependency("ui-test")
ui_config_list = add('ui-configs', f'isa = XCConfigurationList; buildConfigurations = ({plist_list(test_configs("ui-config", "app.yubai.personal.uitests"))}); defaultConfigurationIsVisible = 0; defaultConfigurationName = Debug;')
add('ui-target', f'isa = PBXNativeTarget; buildConfigurationList = {ui_config_list}; buildPhases = ({ui_sources},{ui_frameworks},); buildRules = (); dependencies = ({ui_dependency},); fileSystemSynchronizedGroups = ({ui_folder},); name = YubaiUITests; productName = YubaiUITests; productReference = {ui_product}; productType = "com.apple.product-type.bundle.ui-testing";')

# Core tests run without a host; SampleData.swift and the fixtures belong only to this target.
core_test_sources = phase("core-test-sources", "PBXSourcesBuildPhase")
core_test_dependency = package_product("core-test-package", "YubaiCore")
core_test_link = add("core-test-link", f'isa = PBXBuildFile; productRef = {core_test_dependency};')
core_test_frameworks = phase("core-test-frameworks", "PBXFrameworksBuildPhase", [core_test_link])
core_test_resources = phase("core-test-resources", "PBXResourcesBuildPhase")
core_test_config_list = add("core-test-configs", f'isa = XCConfigurationList; buildConfigurations = ({plist_list(test_configs("core-test-config", "app.yubai.personal.coretests"))}); defaultConfigurationIsVisible = 0; defaultConfigurationName = Debug;')
add("core-test-target", f'isa = PBXNativeTarget; buildConfigurationList = {core_test_config_list}; buildPhases = ({core_test_sources},{core_test_frameworks},{core_test_resources},); buildRules = (); dependencies = (); fileSystemSynchronizedGroups = ({core_test_folder},); name = YubaiCoreTests; packageProductDependencies = ({core_test_dependency},); productName = YubaiCoreTests; productReference = {core_test_product}; productType = "com.apple.product-type.bundle.unit-test";')

# Hosted DS snapshots are iOS-only; SnapshotTesting is never linked to the app.
snapshot_product_dependency = package_product("snapshot-package-product", "SnapshotTesting", snapshot_package)
snapshot_link = add("snapshot-link", f'isa = PBXBuildFile; productRef = {snapshot_product_dependency};')
snapshot_sources = phase("snapshot-sources", "PBXSourcesBuildPhase")
# YubaiDesignSystem is not a dependency here: the host app links it once. A
# second consumer in the same process makes Xcode wrap it in a dynamic framework
# that carries its own copy of YubaiCore. The test imports the host's module.
snapshot_frameworks = phase("snapshot-frameworks", "PBXFrameworksBuildPhase", [snapshot_link])
snapshot_host_dependency = host_dependency("snapshot")
snapshot_config_list = add("snapshot-configs", f'isa = XCConfigurationList; buildConfigurations = ({plist_list(test_configs("snapshot-config", "app.yubai.personal.designsystemtests", 'BUNDLE_LOADER = "$(TEST_HOST)"; TEST_HOST = "$(BUILT_PRODUCTS_DIR)/Yubai.app/Yubai";' + chr(10)))}); defaultConfigurationIsVisible = 0; defaultConfigurationName = Debug;')
add("snapshot-target", f'isa = PBXNativeTarget; buildConfigurationList = {snapshot_config_list}; buildPhases = ({snapshot_sources},{snapshot_frameworks},); buildRules = (); dependencies = ({snapshot_host_dependency},); fileSystemSynchronizedGroups = ({snapshot_folder},); name = YubaiDesignSystemTests; packageProductDependencies = ({snapshot_product_dependency},); productName = YubaiDesignSystemTests; productReference = {snapshot_product}; productType = "com.apple.product-type.bundle.unit-test";')

# 小组件只在 iOS 嵌入；快照桥与控件意图来自 YubaiWidgetSupport，设计系统来自 YubaiDesignSystem，都是包产品。
widget_sources = phase("widget-sources", "PBXSourcesBuildPhase")
widget_core = package_product("widget-core", "YubaiCore")
widget_design = package_product("widget-design-system", "YubaiDesignSystem")
widget_support = package_product("widget-support", "YubaiWidgetSupport")
widget_links = [add(link, f'isa = PBXBuildFile; productRef = {ref};') for link, ref in [
    ("widget-link", widget_core), ("widget-design-system-link", widget_design), ("widget-support-link-extension", widget_support)]]
widget_frameworks = phase("widget-frameworks", "PBXFrameworksBuildPhase", widget_links)
widget_configs = [add("widget-config:" + name, f'''isa = XCBuildConfiguration; baseConfigurationReference = {widget_config}; name = {name}; buildSettings = {{
APPLICATION_EXTENSION_API_ONLY = YES; CODE_SIGN_STYLE = Automatic;
CURRENT_PROJECT_VERSION = 1; MARKETING_VERSION = 2.0.0; GENERATE_INFOPLIST_FILE = NO;
INFOPLIST_FILE = Config/Widgets/Info.plist; IPHONEOS_DEPLOYMENT_TARGET = 26.0;
PRODUCT_BUNDLE_IDENTIFIER = app.yubai.personal.widgets; PRODUCT_NAME = "$(TARGET_NAME)";
SDKROOT = iphoneos; SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
SKIP_INSTALL = YES; SWIFT_VERSION = 5.0; TARGETED_DEVICE_FAMILY = "1,2";
LD_RUNPATH_SEARCH_PATHS = ("$(inherited)", "@executable_path/Frameworks", "@executable_path/../../Frameworks");
}};''') for name in ["Debug", "Release"]]
widget_config_list = add("widget-configs", f'isa = XCConfigurationList; buildConfigurations = ({plist_list(widget_configs)}); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')
add("widget-target", f'isa = PBXNativeTarget; buildConfigurationList = {widget_config_list}; buildPhases = ({widget_sources},{widget_frameworks},); buildRules = (); dependencies = (); fileSystemSynchronizedGroups = ({widget_folder},); name = YubaiWidgets; packageProductDependencies = ({widget_core},{widget_design},{widget_support},); productName = YubaiWidgets; productReference = {widget_product}; productType = "com.apple.product-type.app-extension";')
widget_proxy = add("widget-proxy", f'isa = PBXContainerItemProxy; containerPortal = {project_id}; proxyType = 1; remoteGlobalIDString = {widget_target}; remoteInfo = YubaiWidgets;')
widget_dependency = add("widget-dependency", f'isa = PBXTargetDependency; target = {widget_target}; targetProxy = {widget_proxy}; platformFilter = ios;')
widget_embed = add("widget-embed", f'isa = PBXBuildFile; fileRef = {widget_product}; platformFilter = ios; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy,);}};')
widget_embed_phase = add("widget-embed-phase", f'isa = PBXCopyFilesBuildPhase; buildActionMask = 2147483647; dstPath = ""; dstSubfolderSpec = 13; files = ({widget_embed},); name = "Embed App Extensions"; runOnlyForDeploymentPostprocessing = 0;')

add("target", f'isa = PBXNativeTarget; buildConfigurationList = {config_list}; buildPhases = ({sources},{frameworks},{resources},{widget_embed_phase},); buildRules = (); dependencies = ({widget_dependency},); fileSystemSynchronizedGroups = ({app_folder},); name = Yubai; packageProductDependencies = ({dependency},{design_dependency},{widget_support_dependency},{watchdog_dependency},); productName = Yubai; productReference = {product}; productType = "com.apple.product-type.application";')
add("project", f'isa = PBXProject; attributes = {{BuildIndependentTargetsInParallel = 1; LastUpgradeCheck = 2640; }}; buildConfigurationList = {project_config_list}; compatibilityVersion = "Xcode 16.0"; developmentRegion = "zh-Hans"; hasScannedForEncodings = 0; knownRegions = (en, "zh-Hans", Base,); mainGroup = {group}; packageReferences = ({package},{snapshot_package},); productRefGroup = {products}; projectDirPath = ""; projectRoot = ""; targets = ({plist_list([target, ui_target, core_test_target, snapshot_target, widget_target])});')

content = '// !$*UTF8*$!\n{archiveVersion = 1; classes = {}; objectVersion = 77; objects = {\n'
content += '\n'.join(f'{key} = {{{value}}};' for key, value in sorted(objects.items()))
content += f'\n}}; rootObject = {project_id}; }}\n'
(project / 'project.pbxproj').write_text(content)
schemes = project / 'xcshareddata/xcschemes'; schemes.mkdir(parents=True, exist_ok=True)
reference = f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{target}" BuildableName="Yubai.app" BlueprintName="Yubai" ReferencedContainer="container:Yubai.xcodeproj"/>'
test_reference = f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{ui_target}" BuildableName="YubaiUITests.xctest" BlueprintName="YubaiUITests" ReferencedContainer="container:Yubai.xcodeproj"/>'
core_test_reference = f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{core_test_target}" BuildableName="YubaiCoreTests.xctest" BlueprintName="YubaiCoreTests" ReferencedContainer="container:Yubai.xcodeproj"/>'
snapshot_test_reference = f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{snapshot_target}" BuildableName="YubaiDesignSystemTests.xctest" BlueprintName="YubaiDesignSystemTests" ReferencedContainer="container:Yubai.xcodeproj"/>'
(schemes / 'Yubai.xcscheme').write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="2640" version="1.7">
<BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{reference}</BuildActionEntry></BuildActionEntries></BuildAction>
<TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES"><Testables><TestableReference skipped="NO">{core_test_reference}</TestableReference><TestableReference skipped="NO">{test_reference}</TestableReference><TestableReference skipped="NO">{snapshot_test_reference}</TestableReference></Testables></TestAction>
<LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" debugServiceExtension="internal" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0">{reference}</BuildableProductRunnable></LaunchAction>
<ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"><BuildableProductRunnable runnableDebuggingMode="0">{reference}</BuildableProductRunnable></ProfileAction>
<AnalyzeAction buildConfiguration="Debug"/><ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>''')
print(project)
