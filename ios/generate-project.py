#!/usr/bin/env python3
"""Generate a dependency-free Xcode project; CaptionCore is a local Swift package."""
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent
PROJECT = ROOT / 'ZoeMeet.xcodeproj'


def ident(name):
    return hashlib.sha256(name.encode()).hexdigest()[:24].upper()


def quote(value):
    return json.dumps(str(value))


def generate():
    objects = []

    def add(name, isa, fields):
        objects.append(f'{ident(name)} = {{ isa = {isa}; {fields} }};')
        return ident(name)

    sources = sorted((ROOT / 'ZoeMeet').glob('*.swift'))
    source_ids, file_ids = [], []
    for path in sources:
        file_ids.append(add(path.name, 'PBXFileReference', f'lastKnownFileType = sourcecode.swift; path = {quote(path.name)}; sourceTree = "<group>";'))
        source_ids.append(add('build-' + path.name, 'PBXBuildFile', f'fileRef = {ident(path.name)};'))
    resources = [('PrivacyInfo.xcprivacy', 'text.xml', 'ZoeMeet/PrivacyInfo.xcprivacy'),
                 ('LICENSE.txt', 'text', '../LICENSE'), ('NOTICE.txt', 'text', '../NOTICE')]
    resource_ids, resource_files = [], []
    for name, kind, path in resources:
        resource_files.append(add(name, 'PBXFileReference', f'lastKnownFileType = {kind}; name = {quote(name)}; path = {quote(path)}; sourceTree = "<group>";'))
        resource_ids.append(add('build-' + name, 'PBXBuildFile', f'fileRef = {ident(name)};'))
    info = add('Info.plist', 'PBXFileReference', 'lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = "<group>";')
    app = add('app', 'PBXFileReference', 'explicitFileType = wrapper.application; includeInIndex = 0; path = ZoeMeet.app; sourceTree = BUILT_PRODUCTS_DIR;')
    package = add('package', 'XCLocalSwiftPackageReference', 'relativePath = CaptionCore;')
    product = add('core', 'XCSwiftPackageProductDependency', f'package = {package}; productName = CaptionCore;')
    linked = add('linked', 'PBXBuildFile', f'productRef = {product};')
    src = add('src', 'PBXSourcesBuildPhase', f'buildActionMask = 2147483647; files = ({",".join(source_ids)}); runOnlyForDeploymentPostprocessing = 0;')
    res = add('res', 'PBXResourcesBuildPhase', f'buildActionMask = 2147483647; files = ({",".join(resource_ids)}); runOnlyForDeploymentPostprocessing = 0;')
    frameworks = add('frameworks', 'PBXFrameworksBuildPhase', f'buildActionMask = 2147483647; files = ({linked}); runOnlyForDeploymentPostprocessing = 0;')
    app_group = add('app-group', 'PBXGroup', f'children = ({",".join(file_ids + [info])}); path = ZoeMeet; sourceTree = "<group>";')
    products_group = add('products', 'PBXGroup', f'children = ({app}); name = Products; sourceTree = "<group>";')
    group = add('group', 'PBXGroup', f'children = ({",".join([app_group, products_group] + resource_files)}); sourceTree = "<group>";')
    configs = {'project': [], 'target': []}
    for scope in configs:
        for mode in ['Debug', 'Release']:
            settings = {
                'CLANG_ENABLE_MODULES': 'YES', 'SDKROOT': 'iphoneos', 'IPHONEOS_DEPLOYMENT_TARGET': '16.0',
                'SWIFT_VERSION': '5.0', 'SWIFT_OPTIMIZATION_LEVEL': '-Onone' if mode == 'Debug' else '-O',
                'ONLY_ACTIVE_ARCH': 'YES' if mode == 'Debug' else 'NO',
                'DEBUG_INFORMATION_FORMAT': 'dwarf' if mode == 'Debug' else 'dwarf-with-dsym',
            }
            if scope == 'target':
                settings.update({
                    'CODE_SIGN_STYLE': 'Automatic', 'PRODUCT_BUNDLE_IDENTIFIER': 'io.github.azoezoe.zoe-meet.ios',
                    'PRODUCT_NAME': '$(TARGET_NAME)', 'TARGETED_DEVICE_FAMILY': '1,2',
                    'SUPPORTED_PLATFORMS': 'iphoneos iphonesimulator', 'INFOPLIST_FILE': 'ZoeMeet/Info.plist',
                    'GENERATE_INFOPLIST_FILE': 'NO', 'SUPPORTS_MACCATALYST': 'NO',
                    'LD_RUNPATH_SEARCH_PATHS': '$(inherited) @executable_path/Frameworks',
                })
            fields = ' '.join(f'{key} = {quote(value)};' for key, value in settings.items())
            configs[scope].append(add(scope + mode, 'XCBuildConfiguration', f'name = {mode}; buildSettings = {{ {fields} }};'))
        add(scope + '-configs', 'XCConfigurationList', f'buildConfigurations = ({",".join(configs[scope])}); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')
    target = add('target', 'PBXNativeTarget', f'buildConfigurationList = {ident("target-configs")}; buildPhases = ({src},{frameworks},{res}); buildRules = (); dependencies = (); name = ZoeMeet; packageProductDependencies = ({product}); productName = ZoeMeet; productReference = {app}; productType = "com.apple.product-type.application";')
    project = add('project', 'PBXProject', f'attributes = {{ LastUpgradeCheck = 1600; TargetAttributes = {{ {target} = {{ CreatedOnToolsVersion = 16.0; }}; }}; }}; buildConfigurationList = {ident("project-configs")}; compatibilityVersion = "Xcode 14.0"; developmentRegion = en; hasScannedForEncodings = 0; knownRegions = (en,Base); mainGroup = {group}; productRefGroup = {products_group}; projectDirPath = ""; projectRoot = ""; packageReferences = ({package}); targets = ({target});')
    PROJECT.mkdir(exist_ok=True)
    (PROJECT / 'project.pbxproj').write_text('// !$*UTF8*$!\n{ archiveVersion = 1; classes = {}; objectVersion = 56; objects = {\n' + '\n'.join(objects) + f'\n}}; rootObject = {project}; }}\n')
    schemes = PROJECT / 'xcshareddata/xcschemes'
    schemes.mkdir(parents=True, exist_ok=True)
    reference = f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{target}" BuildableName="ZoeMeet.app" BlueprintName="ZoeMeet" ReferencedContainer="container:ZoeMeet.xcodeproj"/>'
    (schemes / 'ZoeMeet.xcscheme').write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="1600" version="1.3">
  <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{reference}</BuildActionEntry></BuildActionEntries></BuildAction>
  <TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES"><Testables/></TestAction>
  <LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugServiceExtension="internal" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0">{reference}</BuildableProductRunnable></LaunchAction>
  <ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"><BuildableProductRunnable runnableDebuggingMode="0">{reference}</BuildableProductRunnable></ProfileAction>
  <AnalyzeAction buildConfiguration="Debug"/>
  <ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>
''')
    print(f'Generated {PROJECT}')


if __name__ == '__main__':
    generate()
