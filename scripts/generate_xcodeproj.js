const fs = require("fs");
const path = require("path");
const crypto = require("crypto");

const rootDir = path.resolve(__dirname, "..");

function pbxId(seed) {
  return crypto.createHash("md5").update(seed).digest("hex").slice(0, 24).toUpperCase();
}

function walkFiles(dir, extFilter) {
  const results = [];
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      if (!entry.name.endsWith(".xcassets")) {
        results.push(...walkFiles(full, extFilter));
      }
    } else if (!extFilter || extFilter(entry.name)) {
      results.push(full);
    }
  }
  return results.sort();
}

const appSwiftFiles = walkFiles(path.join(rootDir, "SecretBox"), (n) => n.endsWith(".swift"))
  .map((f) => path.relative(rootDir, f).replace(/\\/g, "/"));

const unitTestSwiftFiles = walkFiles(path.join(rootDir, "SecretBoxTests"), (n) => n.endsWith(".swift"))
  .map((f) => path.relative(rootDir, f).replace(/\\/g, "/"));

const uiTestSwiftFiles = walkFiles(path.join(rootDir, "SecretBoxUITests"), (n) => n.endsWith(".swift"))
  .map((f) => path.relative(rootDir, f).replace(/\\/g, "/"));

const resourceEntries = [
  { relPath: "SecretBox/Resources/Assets.xcassets", lastKnownFileType: "folder.assetcatalog" },
  { relPath: "SecretBox/Resources/PrivacyInfo.xcprivacy", lastKnownFileType: "text.plist.xml" },
  { relPath: "SecretBox/Resources/Localizable.xcstrings", lastKnownFileType: "text.json.xcstrings" },
  { relPath: "SecretBox/Resources/InfoPlist.xcstrings", lastKnownFileType: "text.json.xcstrings" }
];

const nonBuildRefs = [
  { relPath: "SecretBox/Resources/Info.plist", lastKnownFileType: "text.plist.xml" },
  { relPath: "SecretBox/StoreKit/SecretBoxProducts.storekit", lastKnownFileType: "text" }
];

const buildFileLines = [];
const fileRefLines = [];

const appSourceBuildIds = [];
const appFileRefIds = [];

for (const rel of appSwiftFiles) {
  const fId = pbxId("fileref:" + rel);
  const bId = pbxId("buildfile:" + rel);
  const name = path.basename(rel);
  appFileRefIds.push(fId);
  appSourceBuildIds.push(bId);
  fileRefLines.push(`\t\t${fId} /* ${name} */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; name = "${name}"; path = "${rel}"; sourceTree = SOURCE_ROOT; };`);
  buildFileLines.push(`\t\t${bId} /* ${name} in Sources */ = {isa = PBXBuildFile; fileRef = ${fId} /* ${name} */; };`);
}

const appResBuildIds = [];
for (const res of resourceEntries) {
  const fId = pbxId("fileref:" + res.relPath);
  const bId = pbxId("buildfile:" + res.relPath);
  const name = path.basename(res.relPath);
  appFileRefIds.push(fId);
  appResBuildIds.push(bId);
  fileRefLines.push(`\t\t${fId} /* ${name} */ = {isa = PBXFileReference; lastKnownFileType = ${res.lastKnownFileType}; name = "${name}"; path = "${res.relPath}"; sourceTree = SOURCE_ROOT; };`);
  buildFileLines.push(`\t\t${bId} /* ${name} in Resources */ = {isa = PBXBuildFile; fileRef = ${fId} /* ${name} */; };`);
}

for (const ref of nonBuildRefs) {
  const fId = pbxId("fileref:" + ref.relPath);
  const name = path.basename(ref.relPath);
  appFileRefIds.push(fId);
  fileRefLines.push(`\t\t${fId} /* ${name} */ = {isa = PBXFileReference; lastKnownFileType = ${ref.lastKnownFileType}; name = "${name}"; path = "${ref.relPath}"; sourceTree = SOURCE_ROOT; };`);
}

const unitSourceBuildIds = [];
const unitFileRefIds = [];
for (const rel of unitTestSwiftFiles) {
  const fId = pbxId("fileref:" + rel);
  const bId = pbxId("buildfile:" + rel);
  const name = path.basename(rel);
  unitFileRefIds.push(fId);
  unitSourceBuildIds.push(bId);
  fileRefLines.push(`\t\t${fId} /* ${name} */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; name = "${name}"; path = "${rel}"; sourceTree = SOURCE_ROOT; };`);
  buildFileLines.push(`\t\t${bId} /* ${name} in Sources */ = {isa = PBXBuildFile; fileRef = ${fId} /* ${name} */; };`);
}

const uiSourceBuildIds = [];
const uiFileRefIds = [];
for (const rel of uiTestSwiftFiles) {
  const fId = pbxId("fileref:" + rel);
  const bId = pbxId("buildfile:" + rel);
  const name = path.basename(rel);
  uiFileRefIds.push(fId);
  uiSourceBuildIds.push(bId);
  fileRefLines.push(`\t\t${fId} /* ${name} */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; name = "${name}"; path = "${rel}"; sourceTree = SOURCE_ROOT; };`);
  buildFileLines.push(`\t\t${bId} /* ${name} in Sources */ = {isa = PBXBuildFile; fileRef = ${fId} /* ${name} */; };`);
}

// Product references
const appProdId = pbxId("prod:SecretBox.app");
const unitProdId = pbxId("prod:SecretBoxTests.xctest");
const uiProdId = pbxId("prod:SecretBoxUITests.xctest");

fileRefLines.push(`\t\t${appProdId} /* SecretBox.app */ = {isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = SecretBox.app; sourceTree = BUILT_PRODUCTS_DIR; };`);
fileRefLines.push(`\t\t${unitProdId} /* SecretBoxTests.xctest */ = {isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = SecretBoxTests.xctest; sourceTree = BUILT_PRODUCTS_DIR; };`);
fileRefLines.push(`\t\t${uiProdId} /* SecretBoxUITests.xctest */ = {isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = SecretBoxUITests.xctest; sourceTree = BUILT_PRODUCTS_DIR; };`);

const projectObjId = pbxId("project:SecretBox");
const mainGroupId = pbxId("group:main");
const appGroupId = pbxId("group:SecretBox");
const unitGroupId = pbxId("group:SecretBoxTests");
const uiGroupId = pbxId("group:SecretBoxUITests");
const productsGroupId = pbxId("group:Products");

const appTargetId = pbxId("target:SecretBox");
const unitTargetId = pbxId("target:SecretBoxTests");
const uiTargetId = pbxId("target:SecretBoxUITests");

const appSourcesPhaseId = pbxId("phase:app:sources");
const appFrameworksPhaseId = pbxId("phase:app:frameworks");
const appResourcesPhaseId = pbxId("phase:app:resources");

const unitSourcesPhaseId = pbxId("phase:unit:sources");
const unitFrameworksPhaseId = pbxId("phase:unit:frameworks");

const uiSourcesPhaseId = pbxId("phase:ui:sources");
const uiFrameworksPhaseId = pbxId("phase:ui:frameworks");

const unitDepId = pbxId("dep:unit->app");
const unitProxyId = pbxId("proxy:unit->app");
const uiDepId = pbxId("dep:ui->app");
const uiProxyId = pbxId("proxy:ui->app");

const projConfListId = pbxId("conflist:project");
const projDebugId = pbxId("conf:proj:debug");
const projReleaseId = pbxId("conf:proj:release");

const appConfListId = pbxId("conflist:app");
const appDebugId = pbxId("conf:app:debug");
const appReleaseId = pbxId("conf:app:release");

const unitConfListId = pbxId("conflist:unit");
const unitDebugId = pbxId("conf:unit:debug");
const unitReleaseId = pbxId("conf:unit:release");

const uiConfListId = pbxId("conflist:ui");
const uiDebugId = pbxId("conf:ui:debug");
const uiReleaseId = pbxId("conf:ui:release");

const pbxproj = `// !$*UTF8*$!
{
	archiveVersion = 1;
	classes = {
	};
	objectVersion = 56;
	objects = {

/* Begin PBXBuildFile section */
${buildFileLines.join("\n")}
/* End PBXBuildFile section */

/* Begin PBXContainerItemProxy section */
		${unitProxyId} /* PBXContainerItemProxy */ = {
			isa = PBXContainerItemProxy;
			containerPortal = ${projectObjId} /* Project object */;
			proxyType = 1;
			remoteGlobalIDString = ${appTargetId};
			remoteInfo = SecretBox;
		};
		${uiProxyId} /* PBXContainerItemProxy */ = {
			isa = PBXContainerItemProxy;
			containerPortal = ${projectObjId} /* Project object */;
			proxyType = 1;
			remoteGlobalIDString = ${appTargetId};
			remoteInfo = SecretBox;
		};
/* End PBXContainerItemProxy section */

/* Begin PBXFileReference section */
${fileRefLines.join("\n")}
/* End PBXFileReference section */

/* Begin PBXFrameworksBuildPhase section */
		${appFrameworksPhaseId} /* Frameworks */ = {
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		};
		${unitFrameworksPhaseId} /* Frameworks */ = {
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		};
		${uiFrameworksPhaseId} /* Frameworks */ = {
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		};
/* End PBXFrameworksBuildPhase section */

/* Begin PBXGroup section */
		${mainGroupId} = {
			isa = PBXGroup;
			children = (
				${appGroupId} /* SecretBox */,
				${unitGroupId} /* SecretBoxTests */,
				${uiGroupId} /* SecretBoxUITests */,
				${productsGroupId} /* Products */,
			);
			sourceTree = SOURCE_ROOT;
		};
		${appGroupId} /* SecretBox */ = {
			isa = PBXGroup;
			children = (
${appFileRefIds.map((id) => `\t\t\t\t${id},`).join("\n")}
			);
			name = SecretBox;
			sourceTree = SOURCE_ROOT;
		};
		${unitGroupId} /* SecretBoxTests */ = {
			isa = PBXGroup;
			children = (
${unitFileRefIds.map((id) => `\t\t\t\t${id},`).join("\n")}
			);
			name = SecretBoxTests;
			sourceTree = SOURCE_ROOT;
		};
		${uiGroupId} /* SecretBoxUITests */ = {
			isa = PBXGroup;
			children = (
${uiFileRefIds.map((id) => `\t\t\t\t${id},`).join("\n")}
			);
			name = SecretBoxUITests;
			sourceTree = SOURCE_ROOT;
		};
		${productsGroupId} /* Products */ = {
			isa = PBXGroup;
			children = (
				${appProdId} /* SecretBox.app */,
				${unitProdId} /* SecretBoxTests.xctest */,
				${uiProdId} /* SecretBoxUITests.xctest */,
			);
			name = Products;
			sourceTree = SOURCE_ROOT;
		};
/* End PBXGroup section */

/* Begin PBXNativeTarget section */
		${appTargetId} /* SecretBox */ = {
			isa = PBXNativeTarget;
			buildConfigurationList = ${appConfListId} /* Build configuration list for PBXNativeTarget "SecretBox" */;
			buildPhases = (
				${appSourcesPhaseId} /* Sources */,
				${appFrameworksPhaseId} /* Frameworks */,
				${appResourcesPhaseId} /* Resources */,
			);
			buildRules = (
			);
			dependencies = (
			);
			name = SecretBox;
			productName = SecretBox;
			productReference = ${appProdId} /* SecretBox.app */;
			productType = "com.apple.product-type.application";
		};
		${unitTargetId} /* SecretBoxTests */ = {
			isa = PBXNativeTarget;
			buildConfigurationList = ${unitConfListId} /* Build configuration list for PBXNativeTarget "SecretBoxTests" */;
			buildPhases = (
				${unitSourcesPhaseId} /* Sources */,
				${unitFrameworksPhaseId} /* Frameworks */,
			);
			buildRules = (
			);
			dependencies = (
				${unitDepId} /* PBXTargetDependency */,
			);
			name = SecretBoxTests;
			productName = SecretBoxTests;
			productReference = ${unitProdId} /* SecretBoxTests.xctest */;
			productType = "com.apple.product-type.bundle.unit-test";
		};
		${uiTargetId} /* SecretBoxUITests */ = {
			isa = PBXNativeTarget;
			buildConfigurationList = ${uiConfListId} /* Build configuration list for PBXNativeTarget "SecretBoxUITests" */;
			buildPhases = (
				${uiSourcesPhaseId} /* Sources */,
				${uiFrameworksPhaseId} /* Frameworks */,
			);
			buildRules = (
			);
			dependencies = (
				${uiDepId} /* PBXTargetDependency */,
			);
			name = SecretBoxUITests;
			productName = SecretBoxUITests;
			productReference = ${uiProdId} /* SecretBoxUITests.xctest */;
			productType = "com.apple.product-type.bundle.ui-testing";
		};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
		${projectObjId} /* Project object */ = {
			isa = PBXProject;
			attributes = {
				BuildIndependentTargetsInParallel = 1;
				LastSwiftUpdateCheck = 1600;
				LastUpgradeCheck = 1600;
				TargetAttributes = {
					${appTargetId} = {
						CreatedOnToolsVersion = 16.0;
					};
					${unitTargetId} = {
						CreatedOnToolsVersion = 16.0;
						TestTargetID = ${appTargetId};
					};
					${uiTargetId} = {
						CreatedOnToolsVersion = 16.0;
						TestTargetID = ${appTargetId};
					};
				};
			};
			buildConfigurationList = ${projConfListId} /* Build configuration list for PBXProject "SecretBox" */;
			compatibilityVersion = "Xcode 14.0";
			developmentRegion = en;
			hasScannedForEncodings = 0;
			knownRegions = (
				en,
				tr,
				Base,
			);
			mainGroup = ${mainGroupId};
			productRefGroup = ${productsGroupId} /* Products */;
			projectDirPath = "";
			projectRoot = "";
			targets = (
				${appTargetId} /* SecretBox */,
				${unitTargetId} /* SecretBoxTests */,
				${uiTargetId} /* SecretBoxUITests */,
			);
		};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
		${appResourcesPhaseId} /* Resources */ = {
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
${appResBuildIds.map((id) => `\t\t\t\t${id},`).join("\n")}
			);
			runOnlyForDeploymentPostprocessing = 0;
		};
/* End PBXResourcesBuildPhase section */

/* Begin PBXSourcesBuildPhase section */
		${appSourcesPhaseId} /* Sources */ = {
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
${appSourceBuildIds.map((id) => `\t\t\t\t${id},`).join("\n")}
			);
			runOnlyForDeploymentPostprocessing = 0;
		};
		${unitSourcesPhaseId} /* Sources */ = {
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
${unitSourceBuildIds.map((id) => `\t\t\t\t${id},`).join("\n")}
			);
			runOnlyForDeploymentPostprocessing = 0;
		};
		${uiSourcesPhaseId} /* Sources */ = {
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
${uiSourceBuildIds.map((id) => `\t\t\t\t${id},`).join("\n")}
			);
			runOnlyForDeploymentPostprocessing = 0;
		};
/* End PBXSourcesBuildPhase section */

/* Begin PBXTargetDependency section */
		${unitDepId} /* PBXTargetDependency */ = {
			isa = PBXTargetDependency;
			target = ${appTargetId} /* SecretBox */;
			targetProxy = ${unitProxyId} /* PBXContainerItemProxy */;
		};
		${uiDepId} /* PBXTargetDependency */ = {
			isa = PBXTargetDependency;
			target = ${appTargetId} /* SecretBox */;
			targetProxy = ${uiProxyId} /* PBXContainerItemProxy */;
		};
/* End PBXTargetDependency section */

/* Begin XCBuildConfiguration section */
		${projDebugId} /* Debug */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				ALWAYS_SEARCH_USER_PATHS = NO;
				CLANG_ENABLE_MODULES = YES;
				CLANG_ENABLE_OBJC_ARC = YES;
				COPY_PHASE_STRIP = NO;
				CURRENT_PROJECT_VERSION = 1;
				DEBUG_INFORMATION_FORMAT = dwarf;
				ENABLE_STRICT_OBJC_MSGSEND = YES;
				ENABLE_TESTABILITY = YES;
				ENABLE_USER_SCRIPT_SANDBOXING = YES;
				GCC_NO_COMMON_BLOCKS = YES;
				GCC_OPTIMIZATION_LEVEL = 0;
				IPHONEOS_DEPLOYMENT_TARGET = 17.0;
				LOCALIZATION_PREFERS_STRING_CATALOGS = YES;
				MARKETING_VERSION = 1.0.0;
				MTL_ENABLE_DEBUG_INFO = INCLUDE_SOURCE;
				ONLY_ACTIVE_ARCH = YES;
				SDKROOT = iphoneos;
				SWIFT_ACTIVE_COMPILATION_CONDITIONS = "DEBUG $(inherited)";
				SWIFT_OPTIMIZATION_LEVEL = "-Onone";
				SWIFT_VERSION = 5.0;
				TARGETED_DEVICE_FAMILY = "1,2";
			};
			name = Debug;
		};
		${projReleaseId} /* Release */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				ALWAYS_SEARCH_USER_PATHS = NO;
				CLANG_ENABLE_MODULES = YES;
				CLANG_ENABLE_OBJC_ARC = YES;
				COPY_PHASE_STRIP = NO;
				CURRENT_PROJECT_VERSION = 1;
				DEBUG_INFORMATION_FORMAT = "dwarf-with-dsym";
				ENABLE_NS_ASSERTIONS = NO;
				ENABLE_STRICT_OBJC_MSGSEND = YES;
				ENABLE_USER_SCRIPT_SANDBOXING = YES;
				GCC_NO_COMMON_BLOCKS = YES;
				IPHONEOS_DEPLOYMENT_TARGET = 17.0;
				LOCALIZATION_PREFERS_STRING_CATALOGS = YES;
				MARKETING_VERSION = 1.0.0;
				MTL_ENABLE_DEBUG_INFO = NO;
				SDKROOT = iphoneos;
				SWIFT_COMPILATION_MODE = wholemodule;
				SWIFT_VERSION = 5.0;
				TARGETED_DEVICE_FAMILY = "1,2";
				VALIDATE_PRODUCT = YES;
			};
			name = Release;
		};
		${appDebugId} /* Debug */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
				ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;
				CODE_SIGN_STYLE = Automatic;
				INFOPLIST_FILE = SecretBox/Resources/Info.plist;
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
				);
				PRODUCT_BUNDLE_IDENTIFIER = com.ardacode.secretbox;
				PRODUCT_NAME = "$(TARGET_NAME)";
				STRING_CATALOG_GENERATE_SYMBOLS = NO;
				SUPPORTS_MACCATALYST = NO;
				SUPPORTS_MAC_DESIGNED_FOR_IPHONE_IPAD = NO;
			};
			name = Debug;
		};
		${appReleaseId} /* Release */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
				ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;
				CODE_SIGN_STYLE = Automatic;
				INFOPLIST_FILE = SecretBox/Resources/Info.plist;
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
				);
				PRODUCT_BUNDLE_IDENTIFIER = com.ardacode.secretbox;
				PRODUCT_NAME = "$(TARGET_NAME)";
				STRING_CATALOG_GENERATE_SYMBOLS = NO;
				SUPPORTS_MACCATALYST = NO;
				SUPPORTS_MAC_DESIGNED_FOR_IPHONE_IPAD = NO;
			};
			name = Release;
		};
		${unitDebugId} /* Debug */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				BUNDLE_LOADER = "$(TEST_HOST)";
				CODE_SIGN_STYLE = Automatic;
				GENERATE_INFOPLIST_FILE = YES;
				PRODUCT_BUNDLE_IDENTIFIER = com.ardacode.secretbox.tests;
				PRODUCT_NAME = "$(TARGET_NAME)";
				TEST_HOST = "$(BUILT_PRODUCTS_DIR)/SecretBox.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/SecretBox";
			};
			name = Debug;
		};
		${unitReleaseId} /* Release */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				BUNDLE_LOADER = "$(TEST_HOST)";
				CODE_SIGN_STYLE = Automatic;
				GENERATE_INFOPLIST_FILE = YES;
				PRODUCT_BUNDLE_IDENTIFIER = com.ardacode.secretbox.tests;
				PRODUCT_NAME = "$(TARGET_NAME)";
				TEST_HOST = "$(BUILT_PRODUCTS_DIR)/SecretBox.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/SecretBox";
			};
			name = Release;
		};
		${uiDebugId} /* Debug */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				CODE_SIGN_STYLE = Automatic;
				GENERATE_INFOPLIST_FILE = YES;
				PRODUCT_BUNDLE_IDENTIFIER = com.ardacode.secretbox.uitests;
				PRODUCT_NAME = "$(TARGET_NAME)";
				TEST_TARGET_NAME = SecretBox;
			};
			name = Debug;
		};
		${uiReleaseId} /* Release */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				CODE_SIGN_STYLE = Automatic;
				GENERATE_INFOPLIST_FILE = YES;
				PRODUCT_BUNDLE_IDENTIFIER = com.ardacode.secretbox.uitests;
				PRODUCT_NAME = "$(TARGET_NAME)";
				TEST_TARGET_NAME = SecretBox;
			};
			name = Release;
		};
/* End XCBuildConfiguration section */

/* Begin XCConfigurationList section */
		${projConfListId} /* Build configuration list for PBXProject "SecretBox" */ = {
			isa = XCConfigurationList;
			buildConfigurations = (
				${projDebugId} /* Debug */,
				${projReleaseId} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		};
		${appConfListId} /* Build configuration list for PBXNativeTarget "SecretBox" */ = {
			isa = XCConfigurationList;
			buildConfigurations = (
				${appDebugId} /* Debug */,
				${appReleaseId} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		};
		${unitConfListId} /* Build configuration list for PBXNativeTarget "SecretBoxTests" */ = {
			isa = XCConfigurationList;
			buildConfigurations = (
				${unitDebugId} /* Debug */,
				${unitReleaseId} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		};
		${uiConfListId} /* Build configuration list for PBXNativeTarget "SecretBoxUITests" */ = {
			isa = XCConfigurationList;
			buildConfigurations = (
				${uiDebugId} /* Debug */,
				${uiReleaseId} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		};
/* End XCConfigurationList section */
	};
	rootObject = ${projectObjId} /* Project object */;
}
`;

const xcscheme = `<?xml version="1.0" encoding="UTF-8"?>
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
               BlueprintIdentifier = "${appTargetId}"
               BuildableName = "SecretBox.app"
               BlueprintName = "SecretBox"
               ReferencedContainer = "container:SecretBox.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      shouldUseLaunchSchemeArgsEnv = "YES"
      codeCoverageEnabled = "YES">
      <Testables>
         <TestableReference
            skipped = "NO">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "${unitTargetId}"
               BuildableName = "SecretBoxTests.xctest"
               BlueprintName = "SecretBoxTests"
               ReferencedContainer = "container:SecretBox.xcodeproj">
            </BuildableReference>
         </TestableReference>
         <TestableReference
            skipped = "NO">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "${uiTargetId}"
               BuildableName = "SecretBoxUITests.xctest"
               BlueprintName = "SecretBoxUITests"
               ReferencedContainer = "container:SecretBox.xcodeproj">
            </BuildableReference>
         </TestableReference>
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
            BlueprintIdentifier = "${appTargetId}"
            BuildableName = "SecretBox.app"
            BlueprintName = "SecretBox"
            ReferencedContainer = "container:SecretBox.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
      <StoreKitConfigurationFileReference
         identifier = "../../SecretBox/StoreKit/SecretBoxProducts.storekit">
      </StoreKitConfigurationFileReference>
   </LaunchAction>
   <ArchiveAction
      buildConfiguration = "Release"
      revealArchiveInOrganizer = "YES">
   </ArchiveAction>
</Scheme>
`;

fs.writeFileSync(path.join(rootDir, "SecretBox.xcodeproj", "project.pbxproj"), pbxproj, "utf8");
fs.writeFileSync(
  path.join(rootDir, "SecretBox.xcodeproj", "xcshareddata", "xcschemes", "SecretBox.xcscheme"),
  xcscheme,
  "utf8"
);

console.log(
  `Generated SecretBox.xcodeproj with ${appSwiftFiles.length} app Swift files, ${unitTestSwiftFiles.length} unit test files, and ${uiTestSwiftFiles.length} UI test files.`
);
