#!/usr/bin/env python3
"""Generate the Xcode project and hosted DS snapshots from checked-in sources."""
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
# App sources: the top level plus feature subfolders such as State/.
app_root = root / "Sources/YubaiApp"
source_files = sorted(app_root.rglob("*.swift"), key=lambda f: (len(f.relative_to(app_root).parts) > 1, str(f.relative_to(app_root))))
refs, builds = [], []
for file in source_files:
    inner = str(file.relative_to(app_root))
    ref = add(str(file.relative_to(root)), f'isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = {quote(inner)}; sourceTree = "<group>";')
    refs.append(ref)
    builds.append(add("build:" + inner, f'isa = PBXBuildFile; fileRef = {ref};'))
assets = add("assets", 'isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = Assets.xcassets; sourceTree = "<group>";')
asset_build = add("asset-build", f'isa = PBXBuildFile; fileRef = {assets};')
refs.append(assets)
privacy = add("privacy", 'isa = PBXFileReference; lastKnownFileType = text.xml; path = PrivacyInfo.xcprivacy; sourceTree = "<group>";')
refs.append(privacy)
privacy_build = add("privacy-build", f'isa = PBXBuildFile; fileRef = {privacy};')
# iOS and unsandboxed macOS share the iCloud-only file; iCloud.xcconfig selects the sandbox variants.
entitlements = add("icloud-entitlements", 'isa = PBXFileReference; lastKnownFileType = text.plist.entitlements; path = Yubai-iCloud.entitlements; sourceTree = "<group>";')
refs.append(entitlements)
for key, filename in [("mac-entitlements", "Yubai-macOS.entitlements"), ("mac-icloud-entitlements", "Yubai-macOS-iCloud.entitlements")]:
    refs.append(add(key, f'isa = PBXFileReference; lastKnownFileType = text.plist.entitlements; path = {filename}; sourceTree = "<group>";'))
config_ref = add("icloud-config", 'isa = PBXFileReference; lastKnownFileType = text.xcconfig; path = Config/iCloud.xcconfig; sourceTree = "<group>";')
signing_ref = add("signing-config", 'isa = PBXFileReference; lastKnownFileType = text.xcconfig; path = Config/Signing.xcconfig; sourceTree = "<group>";')
source_group = add("app-group", f'isa = PBXGroup; children = ({",".join(refs)},); path = Sources/YubaiApp; sourceTree = "<group>";')
product = add("product", 'isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = Yubai.app; sourceTree = BUILT_PRODUCTS_DIR;')
products = add("products", f'isa = PBXGroup; children = ({product},); name = Products; sourceTree = "<group>";')
group = add("root-group", f'isa = PBXGroup; children = ({source_group},{config_ref},{signing_ref},{products},); sourceTree = "<group>";')
package = add("package", 'isa = XCLocalSwiftPackageReference; relativePath = .;')
dependency = add("core-dependency", f'isa = XCSwiftPackageProductDependency; package = {package}; productName = YubaiCore;')
framework = add("core-link", f'isa = PBXBuildFile; productRef = {dependency};')
watchdog_dependency = add("watchdog-dependency", f'isa = XCSwiftPackageProductDependency; package = {package}; productName = CUITestWatchdog;')
watchdog_framework = add("watchdog-link", f'isa = PBXBuildFile; productRef = {watchdog_dependency};')
design_dependency = add("design-system-dependency", f'isa = XCSwiftPackageProductDependency; package = {package}; productName = YubaiDesignSystem;')
design_framework = add("design-system-link", f'isa = PBXBuildFile; productRef = {design_dependency};')
sources = add("sources", f'isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = ({",".join(builds)},); runOnlyForDeploymentPostprocessing = 0;')
frameworks = add("frameworks", f'isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = ({framework},{design_framework},{watchdog_framework},); runOnlyForDeploymentPostprocessing = 0;')
resources = add("resources", f'isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = ({asset_build},{privacy_build},); runOnlyForDeploymentPostprocessing = 0;')
settings = '''ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
    CODE_SIGN_STYLE = Automatic;
    CURRENT_PROJECT_VERSION = 1;
    GENERATE_INFOPLIST_FILE = NO;
    INFOPLIST_FILE = Sources/YubaiApp/Info.plist;
    IPHONEOS_DEPLOYMENT_TARGET = 26.0;
    MACOSX_DEPLOYMENT_TARGET = 14.0;
    MARKETING_VERSION = 2.0.0;
    PRODUCT_BUNDLE_IDENTIFIER = app.yubai.personal;
    PRODUCT_NAME = Yubai;
    SDKROOT = auto;
    SUPPORTED_PLATFORMS = "iphoneos iphonesimulator macosx";
    SUPPORTS_MACCATALYST = NO;
    SWIFT_VERSION = 5.0;
    TARGETED_DEVICE_FAMILY = "1,2";
    LD_RUNPATH_SEARCH_PATHS = ("$(inherited)", "@executable_path/Frameworks", "@executable_path/../Frameworks");
'''
configs = []
for name in ["Debug", "Release"]:
    optimization = '-Onone' if name == 'Debug' else '-O'
    configs.append(add("target-config:" + name, f'isa = XCBuildConfiguration; baseConfigurationReference = {config_ref}; buildSettings = {{{settings} ONLY_ACTIVE_ARCH = {"YES" if name == "Debug" else "NO"}; SWIFT_ACTIVE_COMPILATION_CONDITIONS = {quote("$(inherited) DEBUG" if name == "Debug" else "$(inherited)")}; SWIFT_OPTIMIZATION_LEVEL = {quote(optimization)}; DEBUG_INFORMATION_FORMAT = "dwarf-with-dsym"; }}; name = {name};'))
config_list = add("target-configs", f'isa = XCConfigurationList; buildConfigurations = ({",".join(configs)},); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')
target = add("target", f'isa = PBXNativeTarget; buildConfigurationList = {config_list}; buildPhases = ({sources},{frameworks},{resources},); buildRules = (); dependencies = (); name = Yubai; packageProductDependencies = ({dependency},{design_dependency},{watchdog_dependency},); productName = Yubai; productReference = {product}; productType = "com.apple.product-type.application";')
project_configs = [add("project-config:" + name, f'isa = XCBuildConfiguration; buildSettings = {{CLANG_ENABLE_MODULES = YES; SWIFT_VERSION = 5.0; ENABLE_USER_SCRIPT_SANDBOXING = YES; ENABLE_TESTABILITY = {"YES" if name == "Debug" else "NO"};}}; name = {name};') for name in ['Debug', 'Release']]
project_config_list = add("project-configs", f'isa = XCConfigurationList; buildConfigurations = ({",".join(project_configs)},); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')
project_id = add("project", f'isa = PBXProject; attributes = {{BuildIndependentTargetsInParallel = 1; LastUpgradeCheck = 2640; }}; buildConfigurationList = {project_config_list}; compatibilityVersion = "Xcode 16.0"; developmentRegion = "zh-Hans"; hasScannedForEncodings = 0; knownRegions = (en, "zh-Hans", Base,); mainGroup = {group}; packageReferences = ({package},); productRefGroup = {products}; projectDirPath = ""; projectRoot = ""; targets = ({target},);')
ui_refs, ui_builds = [], []
for file in sorted((root / "Tests/YubaiUITests").glob("*.swift")):
    # Preserve the established AppFlow object IDs when adding more UI test files.
    suffix = "" if file.name == "AppFlowTests.swift" else ":" + file.name
    ref = add("ui-test-file" + suffix, f'isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = {quote(file.relative_to(root))}; sourceTree = "<group>";')
    ui_refs.append(ref)
    ui_builds.append(add("ui-test-file-build" + suffix, f'isa = PBXBuildFile; fileRef = {ref};'))
motion_ref = ident("Sources/YubaiApp/MotionEntryChange.swift")
motion_ui_build = add("motion-ui-test-build", f'isa = PBXBuildFile; fileRef = {motion_ref};')
objects[group] = objects[group].replace(f'{source_group},{config_ref},{signing_ref},{products},', f'{source_group},{config_ref},{signing_ref},{",".join(ui_refs)},{products},')
ui_product = add("ui-test-product", 'isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = YubaiUITests.xctest; sourceTree = BUILT_PRODUCTS_DIR;')
objects[products] = objects[products].replace(f'{product},', f'{product},{ui_product},')
ui_sources = add("ui-test-sources", f'isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = ({",".join(ui_builds + [motion_ui_build])},); runOnlyForDeploymentPostprocessing = 0;')
ui_frameworks = add("ui-test-frameworks", 'isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0;')
ui_proxy = add("ui-test-proxy", f'isa = PBXContainerItemProxy; containerPortal = {project_id}; proxyType = 1; remoteGlobalIDString = {target}; remoteInfo = Yubai;')
ui_dependency = add("ui-test-dependency", f'isa = PBXTargetDependency; target = {target}; targetProxy = {ui_proxy};')
ui_configs = [add('ui-config:' + name, f'''isa = XCBuildConfiguration; baseConfigurationReference = {signing_ref}; name = {name}; buildSettings = {{
CODE_SIGN_STYLE = Automatic; GENERATE_INFOPLIST_FILE = YES; IPHONEOS_DEPLOYMENT_TARGET = 26.0;
PRODUCT_BUNDLE_IDENTIFIER = app.yubai.personal.uitests; PRODUCT_NAME = "$(TARGET_NAME)";
SDKROOT = iphoneos; SUPPORTED_PLATFORMS = "iphoneos iphonesimulator"; SWIFT_VERSION = 5.0;
TARGETED_DEVICE_FAMILY = "1,2"; TEST_TARGET_NAME = Yubai; ONLY_ACTIVE_ARCH = YES;
}};''') for name in ['Debug', 'Release']]
ui_config_list = add('ui-configs', f'isa = XCConfigurationList; buildConfigurations = ({",".join(ui_configs)},); defaultConfigurationIsVisible = 0; defaultConfigurationName = Debug;')
ui_target = add('ui-target', f'isa = PBXNativeTarget; buildConfigurationList = {ui_config_list}; buildPhases = ({ui_sources},{ui_frameworks},); buildRules = (); dependencies = ({ui_dependency},); name = YubaiUITests; productName = YubaiUITests; productReference = {ui_product}; productType = "com.apple.product-type.bundle.ui-testing";')
objects[project_id] = objects[project_id].replace(f'targets = ({target},);', f'targets = ({target},{ui_target},);')
# Core fixtures belong only to the unit-test target, including SampleData.swift.
core_test_refs, core_test_builds = [], []
for file in sorted((root / "Tests/YubaiCoreTests").glob("*.swift")):
    ref = add("core-test-ref:" + file.name, f'isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = {quote(file.name)}; sourceTree = "<group>";')
    core_test_refs.append(ref)
    core_test_builds.append(add("core-test-build:" + file.name, f'isa = PBXBuildFile; fileRef = {ref};'))
fixtures_ref = add("core-test-fixtures", 'isa = PBXFileReference; lastKnownFileType = folder; path = Fixtures; sourceTree = "<group>";')
fixtures_build = add("core-test-fixtures-build", f'isa = PBXBuildFile; fileRef = {fixtures_ref};')
core_test_refs.append(fixtures_ref)
core_test_group = add("core-test-group", f'isa = PBXGroup; children = ({",".join(core_test_refs)},); path = Tests/YubaiCoreTests; sourceTree = "<group>";')
objects[group] = objects[group].replace(f'{source_group},', f'{source_group},{core_test_group},')
core_test_product = add("core-test-product", 'isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = YubaiCoreTests.xctest; sourceTree = BUILT_PRODUCTS_DIR;')
objects[products] = objects[products].replace(f'{product},', f'{product},{core_test_product},')
core_test_sources = add("core-test-sources", f'isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = ({",".join(core_test_builds)},); runOnlyForDeploymentPostprocessing = 0;')
core_test_dependency = add("core-test-package", f'isa = XCSwiftPackageProductDependency; package = {package}; productName = YubaiCore;')
core_test_link = add("core-test-link", f'isa = PBXBuildFile; productRef = {core_test_dependency};')
core_test_frameworks = add("core-test-frameworks", f'isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = ({core_test_link},); runOnlyForDeploymentPostprocessing = 0;')
core_test_resources = add("core-test-resources", f'isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = ({fixtures_build},); runOnlyForDeploymentPostprocessing = 0;')
core_test_configs = [add("core-test-config:" + name, f'''isa = XCBuildConfiguration; baseConfigurationReference = {signing_ref}; name = {name}; buildSettings = {{
CODE_SIGN_STYLE = Automatic; GENERATE_INFOPLIST_FILE = YES; IPHONEOS_DEPLOYMENT_TARGET = 26.0; MACOSX_DEPLOYMENT_TARGET = 14.0;
PRODUCT_BUNDLE_IDENTIFIER = app.yubai.personal.coretests; PRODUCT_NAME = "$(TARGET_NAME)";
SDKROOT = auto; SUPPORTED_PLATFORMS = "iphoneos iphonesimulator macosx"; SWIFT_VERSION = 5.0;
SWIFT_ACTIVE_COMPILATION_CONDITIONS = {quote("DEBUG" if name == "Debug" else "")};
TARGETED_DEVICE_FAMILY = "1,2"; ONLY_ACTIVE_ARCH = YES;
}};''') for name in ["Debug", "Release"]]
core_test_config_list = add("core-test-configs", f'isa = XCConfigurationList; buildConfigurations = ({",".join(core_test_configs)},); defaultConfigurationIsVisible = 0; defaultConfigurationName = Debug;')
core_test_target = add("core-test-target", f'isa = PBXNativeTarget; buildConfigurationList = {core_test_config_list}; buildPhases = ({core_test_sources},{core_test_frameworks},{core_test_resources},); buildRules = (); dependencies = (); name = YubaiCoreTests; packageProductDependencies = ({core_test_dependency},); productName = YubaiCoreTests; productReference = {core_test_product}; productType = "com.apple.product-type.bundle.unit-test";')
objects[project_id] = objects[project_id].replace(f'targets = ({target},{ui_target},);', f'targets = ({target},{ui_target},{core_test_target},);')
# Hosted DS snapshots are iOS-only; SnapshotTesting is never linked to the app.
snapshot_package = add("snapshot-package", 'isa = XCRemoteSwiftPackageReference; repositoryURL = "https://github.com/pointfreeco/swift-snapshot-testing"; requirement = {kind = exactVersion; version = 1.19.6;};')
snapshot_product_dependency = add("snapshot-package-product", f'isa = XCSwiftPackageProductDependency; package = {snapshot_package}; productName = SnapshotTesting;')
snapshot_link = add("snapshot-link", f'isa = PBXBuildFile; productRef = {snapshot_product_dependency};')
snapshot_refs, snapshot_builds = [], []
for file in sorted((root / "Tests/YubaiDesignSystemTests").glob("*.swift")):
    ref = add("snapshot-ref:" + file.name, f'isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = {quote(file.name)}; sourceTree = "<group>";')
    snapshot_refs.append(ref)
    snapshot_builds.append(add("snapshot-build:" + file.name, f'isa = PBXBuildFile; fileRef = {ref};'))
snapshot_group = add("snapshot-group", f'isa = PBXGroup; children = ({",".join(snapshot_refs)},); path = Tests/YubaiDesignSystemTests; sourceTree = "<group>";')
objects[group] = objects[group].replace(f'{source_group},', f'{source_group},{snapshot_group},')
snapshot_product = add("snapshot-product", 'isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = YubaiDesignSystemTests.xctest; sourceTree = BUILT_PRODUCTS_DIR;')
objects[products] = objects[products].replace(f'{product},', f'{product},{snapshot_product},')
snapshot_sources = add("snapshot-sources", f'isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = ({",".join(snapshot_builds)},); runOnlyForDeploymentPostprocessing = 0;')
# YubaiDesignSystem is not a dependency here: the host app links it once. A
# second consumer in the same process makes Xcode wrap it in a dynamic framework
# that carries its own copy of YubaiCore. The test imports the host's module.
snapshot_frameworks = add("snapshot-frameworks", f'isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = ({snapshot_link},); runOnlyForDeploymentPostprocessing = 0;')
snapshot_proxy = add("snapshot-proxy", f'isa = PBXContainerItemProxy; containerPortal = {project_id}; proxyType = 1; remoteGlobalIDString = {target}; remoteInfo = Yubai;')
snapshot_host_dependency = add("snapshot-host-dependency", f'isa = PBXTargetDependency; target = {target}; targetProxy = {snapshot_proxy};')
snapshot_configs = [add("snapshot-config:" + name, f'''isa = XCBuildConfiguration; baseConfigurationReference = {signing_ref}; name = {name}; buildSettings = {{
BUNDLE_LOADER = "$(TEST_HOST)"; TEST_HOST = "$(BUILT_PRODUCTS_DIR)/Yubai.app/Yubai";
CODE_SIGN_STYLE = Automatic; GENERATE_INFOPLIST_FILE = YES; IPHONEOS_DEPLOYMENT_TARGET = 26.0;
PRODUCT_BUNDLE_IDENTIFIER = app.yubai.personal.designsystemtests; PRODUCT_NAME = "$(TARGET_NAME)";
SDKROOT = iphoneos; SUPPORTED_PLATFORMS = "iphoneos iphonesimulator"; SWIFT_VERSION = 5.0;
SWIFT_ACTIVE_COMPILATION_CONDITIONS = {quote("DEBUG" if name == "Debug" else "")};
TARGETED_DEVICE_FAMILY = "1,2"; ONLY_ACTIVE_ARCH = YES;
LD_RUNPATH_SEARCH_PATHS = ("$(inherited)", "@executable_path/Frameworks", "@loader_path/Frameworks");
}};''') for name in ["Debug", "Release"]]
snapshot_config_list = add("snapshot-configs", f'isa = XCConfigurationList; buildConfigurations = ({",".join(snapshot_configs)},); defaultConfigurationIsVisible = 0; defaultConfigurationName = Debug;')
snapshot_target = add("snapshot-target", f'isa = PBXNativeTarget; buildConfigurationList = {snapshot_config_list}; buildPhases = ({snapshot_sources},{snapshot_frameworks},); buildRules = (); dependencies = ({snapshot_host_dependency},); name = YubaiDesignSystemTests; packageProductDependencies = ({snapshot_product_dependency},); productName = YubaiDesignSystemTests; productReference = {snapshot_product}; productType = "com.apple.product-type.bundle.unit-test";')
objects[project_id] = objects[project_id].replace(f'packageReferences = ({package},);', f'packageReferences = ({package},{snapshot_package},);').replace(f'{core_test_target},);', f'{core_test_target},{snapshot_target},);')
# 小组件只在 iOS 嵌入；两个共享源文件均不包含账本写入实现，设计系统走 YubaiDesignSystem 包产品。
widget_refs, widget_builds = [], []
for file in sorted((root / "Sources/YubaiWidgets").glob("*.swift")):
    ref = add("widget-ref:" + file.name, f'isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = {quote(file.name)}; sourceTree = "<group>";')
    widget_refs.append(ref)
    widget_builds.append(add("widget-build:" + file.name, f'isa = PBXBuildFile; fileRef = {ref};'))
for filename in ["CaptureWidgetSupport.swift", "CaptureControlIntent.swift"]:
    ref = ident("Sources/YubaiApp/" + filename)
    widget_builds.append(add("widget-shared:" + filename, f'isa = PBXBuildFile; fileRef = {ref};'))
for filename in ["Info.plist", "YubaiWidgets.entitlements"]:
    widget_refs.append(add("widget-extra:" + filename, f'isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = {quote(filename)}; sourceTree = "<group>";'))
widget_group = add("widgets-group", f'isa = PBXGroup; children = ({",".join(widget_refs)},); path = Sources/YubaiWidgets; sourceTree = "<group>";')
widget_config = add("widgets-config", 'isa = PBXFileReference; lastKnownFileType = text.xcconfig; path = Config/Widgets.xcconfig; sourceTree = "<group>";')
app_group_config = add("app-group-config", 'isa = PBXFileReference; lastKnownFileType = text.xcconfig; path = Config/AppGroup.xcconfig; sourceTree = "<group>";')
objects[group] = objects[group].replace(f'{source_group},', f'{source_group},{widget_group},{widget_config},{app_group_config},')
widget_product = add("widget-product", 'isa = PBXFileReference; explicitFileType = "wrapper.app-extension"; includeInIndex = 0; path = YubaiWidgets.appex; sourceTree = BUILT_PRODUCTS_DIR;')
objects[products] = objects[products].replace(f'{product},', f'{product},{widget_product},')
widget_sources = add("widget-sources", f'isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = ({",".join(widget_builds)},); runOnlyForDeploymentPostprocessing = 0;')
widget_core = add("widget-core", f'isa = XCSwiftPackageProductDependency; package = {package}; productName = YubaiCore;')
widget_link = add("widget-link", f'isa = PBXBuildFile; productRef = {widget_core};')
widget_design = add("widget-design-system", f'isa = XCSwiftPackageProductDependency; package = {package}; productName = YubaiDesignSystem;')
widget_design_link = add("widget-design-system-link", f'isa = PBXBuildFile; productRef = {widget_design};')
widget_frameworks = add("widget-frameworks", f'isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = ({widget_link},{widget_design_link},); runOnlyForDeploymentPostprocessing = 0;')
widget_configs = [add("widget-config:" + name, f'''isa = XCBuildConfiguration; baseConfigurationReference = {widget_config}; name = {name}; buildSettings = {{
APPLICATION_EXTENSION_API_ONLY = YES; CODE_SIGN_STYLE = Automatic;
CURRENT_PROJECT_VERSION = 1; MARKETING_VERSION = 2.0.0; GENERATE_INFOPLIST_FILE = NO;
INFOPLIST_FILE = Sources/YubaiWidgets/Info.plist; IPHONEOS_DEPLOYMENT_TARGET = 26.0;
PRODUCT_BUNDLE_IDENTIFIER = app.yubai.personal.widgets; PRODUCT_NAME = "$(TARGET_NAME)";
SDKROOT = iphoneos; SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
SKIP_INSTALL = YES; SWIFT_VERSION = 5.0; TARGETED_DEVICE_FAMILY = "1,2";
LD_RUNPATH_SEARCH_PATHS = ("$(inherited)", "@executable_path/Frameworks", "@executable_path/../../Frameworks");
}};''') for name in ["Debug", "Release"]]
widget_config_list = add("widget-configs", f'isa = XCConfigurationList; buildConfigurations = ({",".join(widget_configs)},); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')
widget_target = add("widget-target", f'isa = PBXNativeTarget; buildConfigurationList = {widget_config_list}; buildPhases = ({widget_sources},{widget_frameworks},); buildRules = (); dependencies = (); name = YubaiWidgets; packageProductDependencies = ({widget_core},{widget_design},); productName = YubaiWidgets; productReference = {widget_product}; productType = "com.apple.product-type.app-extension";')
widget_proxy = add("widget-proxy", f'isa = PBXContainerItemProxy; containerPortal = {project_id}; proxyType = 1; remoteGlobalIDString = {widget_target}; remoteInfo = YubaiWidgets;')
widget_dependency = add("widget-dependency", f'isa = PBXTargetDependency; target = {widget_target}; targetProxy = {widget_proxy}; platformFilter = ios;')
widget_embed = add("widget-embed", f'isa = PBXBuildFile; fileRef = {widget_product}; platformFilter = ios; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy,);}};')
widget_embed_phase = add("widget-embed-phase", f'isa = PBXCopyFilesBuildPhase; buildActionMask = 2147483647; dstPath = ""; dstSubfolderSpec = 13; files = ({widget_embed},); name = "Embed App Extensions"; runOnlyForDeploymentPostprocessing = 0;')
objects[target] = objects[target].replace(f'{resources},', f'{resources},{widget_embed_phase},').replace('dependencies = ();', f'dependencies = ({widget_dependency},);')
objects[project_id] = objects[project_id].replace(f'{snapshot_target},);', f'{snapshot_target},{widget_target},);')
for filename in ["Yubai-AppGroup.entitlements", "Yubai-iCloud-AppGroup.entitlements"]:
    ref = add("app-extra:" + filename, f'isa = PBXFileReference; lastKnownFileType = text.plist.entitlements; path = {quote(filename)}; sourceTree = "<group>";')
    objects[source_group] = objects[source_group].replace('children = (', f'children = ({ref},', 1)
content = '// !$*UTF8*$!\n{archiveVersion = 1; classes = {}; objectVersion = 77; objects = {\n'
content += '\n'.join(f'{key} = {{{value}}};' for key, value in objects.items())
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
