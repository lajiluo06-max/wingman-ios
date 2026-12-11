import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "Wingman.xcodeproj", "project.pbxproj")

def uid(prefix, n):
    # Xcode 使用 24 位十六进制 ID
    return prefix + "0" * 18 + f"{n:02d}"

FR = lambda n: uid("AAAA", n)   # file ref
BF = lambda n: uid("BBBB", n)   # build file
GR = lambda n: uid("CCCC", n)   # group
PH = lambda n: uid("DDDD", n)   # build phase
TG = lambda n: uid("EEEE", n)   # target
CF = lambda n: uid("FFFF", n)   # build config
CL = lambda n: uid("1111", n)   # config list
PJ = uid("2222", 1)
PR = lambda n: uid("4444", n)   # proxy / dependency

proj_id = PJ
app_t = TG(1)
kbd_t = TG(2)

# ---------- 文件清单 ----------
app_sources = [
    ("WingmanApp.swift", "Wingman/WingmanApp.swift"),
    ("Models.swift", "Wingman/Models.swift"),
    ("SharedSettings.swift", "Wingman/SharedSettings.swift"),
    ("ChatParser.swift", "Wingman/ChatParser.swift"),
    ("PromptBuilder.swift", "Wingman/PromptBuilder.swift"),
    ("LLMClient.swift", "Wingman/LLMClient.swift"),
]
kbd_own_sources = [
    ("KeyboardViewController.swift", "WingmanKeyboard/KeyboardViewController.swift"),
    ("KeyboardRootView.swift", "WingmanKeyboard/KeyboardRootView.swift"),
]
shared_for_kbd = [
    ("Models.swift", "Wingman/Models.swift"),
    ("SharedSettings.swift", "Wingman/SharedSettings.swift"),
    ("ChatParser.swift", "Wingman/ChatParser.swift"),
    ("PromptBuilder.swift", "Wingman/PromptBuilder.swift"),
    ("LLMClient.swift", "Wingman/LLMClient.swift"),
]
other_files = [
    ("Assets.xcassets", "Wingman/Assets.xcassets"),
    ("PrivacyInfo.xcprivacy", "Wingman/PrivacyInfo.xcprivacy"),
    ("Wingman.entitlements", "Wingman/Wingman.entitlements"),
    ("Info.plist", "WingmanKeyboard/Info.plist"),
    ("KeyboardPrivacyInfo.xcprivacy", "WingmanKeyboard/PrivacyInfo.xcprivacy"),
    ("WingmanKeyboard.entitlements", "WingmanKeyboard/WingmanKeyboard.entitlements"),
]

# 分配 ID（同名共享文件需要各自独立的 build file 条目，fileRef 可共用）
file_refs = {}   # path -> id
build_files = []  # (id, file_ref_id, name, target)

counter = 1
def ref_for(path):
    global counter
    if path not in file_refs:
        file_refs[path] = FR(counter)
        counter += 1
    return file_refs[path]

bf_counter = 1
def add_bf(path, comment, target):
    global bf_counter
    bid = BF(bf_counter)
    bf_counter += 1
    build_files.append((bid, ref_for(path), comment, target))
    return bid

app_src_build = []
for name, path in app_sources:
    app_src_build.append(add_bf(path, name + " in Sources", "app"))
app_res_build = []
app_res_build.append(add_bf("Wingman/Assets.xcassets", "Assets.xcassets in Resources", "app"))
app_res_build.append(add_bf("Wingman/PrivacyInfo.xcprivacy", "PrivacyInfo.xcprivacy in Resources", "app"))

kbd_src_build = []
for name, path in kbd_own_sources + shared_for_kbd:
    kbd_src_build.append(add_bf(path, name + " in Sources", "kbd"))
kbd_res_build = [add_bf("WingmanKeyboard/PrivacyInfo.xcprivacy", "PrivacyInfo.xcprivacy in Resources", "kbd")]

for name, path in other_files:
    ref_for(path)

product_app = FR(90)
product_kbd = FR(91)
embed_build = BF(92)

# ---------- 组装 ----------
L = []
L.append("// !$*UTF8*$!")
L.append("{")
L.append("\tarchiveVersion = 1;")
L.append("\tclasses = {\n\t};")
L.append("\tobjectVersion = 56;")
L.append("\tobjects = {")
L.append("")

# PBXBuildFile
L.append("/* Begin PBXBuildFile section */")
for bid, fid, comment, _ in build_files:
    L.append(f"\t\t{bid} /* {comment} */ = {{isa = PBXBuildFile; fileRef = {fid} /* {os.path.basename(comment.split(' in ')[0])} */; }};")
L.append(f"\t\t{embed_build} /* Wingman Keyboard.appex in Embed Foundation Extensions */ = {{isa = PBXBuildFile; fileRef = {product_kbd} /* Wingman Keyboard.appex */; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }};")
L.append("/* End PBXBuildFile section */")
L.append("")

# PBXContainerItemProxy
L.append("/* Begin PBXContainerItemProxy section */")
L.append(f"\t\t{PR(1)} /* PBXContainerItemProxy */ = {{")
L.append("\t\t\tisa = PBXContainerItemProxy;")
L.append(f"\t\t\tcontainerPortal = {proj_id} /* Project object */;")
L.append("\t\t\tproxyType = 1;")
L.append(f"\t\t\tremoteGlobalIDString = {kbd_t};")
L.append('\t\t\tremoteInfo = "Wingman Keyboard";')
L.append("\t\t};")
L.append("/* End PBXContainerItemProxy section */")
L.append("")

# PBXCopyFilesBuildPhase
L.append("/* Begin PBXCopyFilesBuildPhase section */")
L.append(f"\t\t{PH(4)} /* Embed Foundation Extensions */ = {{")
L.append("\t\t\tisa = PBXCopyFilesBuildPhase;")
L.append("\t\t\tbuildActionMask = 2147483647;")
L.append('\t\t\tdstPath = "";')
L.append("\t\t\tdstSubfolderSpec = 13;")
L.append("\t\t\tfiles = (")
L.append(f"\t\t\t\t{embed_build} /* Wingman Keyboard.appex in Embed Foundation Extensions */,")
L.append("\t\t\t);")
L.append('\t\t\tname = "Embed Foundation Extensions";')
L.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
L.append("\t\t};")
L.append("/* End PBXCopyFilesBuildPhase section */")
L.append("")

# PBXFileReference
L.append("/* Begin PBXFileReference section */")
def fileref(fid, name, path, ftype, extra=""):
    L.append(f"\t\t{fid} /* {name} */ = {{isa = PBXFileReference; {extra}path = {path}; sourceTree = \"<group>\"; }};")

for path, fid in file_refs.items():
    name = os.path.basename(path)
    if path.endswith(".swift"):
        fileref(fid, name, name, "swift", "lastKnownFileType = sourcecode.swift; ")
    elif path.endswith(".xcassets"):
        fileref(fid, name, name, "folder.assetcatalog", "lastKnownFileType = folder.assetcatalog; ")
    elif path.endswith(".xcprivacy"):
        fileref(fid, name, name, "xml", "lastKnownFileType = text.xml; ")
    elif path.endswith(".entitlements"):
        fileref(fid, name, name, "xml", "lastKnownFileType = text.plist.entitlements; ")
    elif path.endswith(".plist"):
        fileref(fid, name, name, "xml", "lastKnownFileType = text.plist.xml; ")

L.append(f'\t\t{product_app} /* Wingman.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = Wingman.app; sourceTree = BUILT_PRODUCTS_DIR; }};')
L.append(f'\t\t{product_kbd} /* Wingman Keyboard.appex */ = {{isa = PBXFileReference; explicitFileType = "wrapper.app-extension"; includeInIndex = 0; path = "Wingman Keyboard.appex"; sourceTree = BUILT_PRODUCTS_DIR; }};')
L.append("/* End PBXFileReference section */")
L.append("")

# PBXFrameworksBuildPhase
L.append("/* Begin PBXFrameworksBuildPhase section */")
for idx, label in ((1, "Wingman"), (2, "Wingman Keyboard")):
    L.append(f"\t\t{PH(idx + 10)} /* Frameworks */ = {{")
    L.append("\t\t\tisa = PBXFrameworksBuildPhase;")
    L.append("\t\t\tbuildActionMask = 2147483647;")
    L.append("\t\t\tfiles = (\n\t\t\t);")
    L.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    L.append("\t\t};")
L.append("/* End PBXFrameworksBuildPhase section */")
L.append("")

# PBXGroup
L.append("/* Begin PBXGroup section */")
L.append(f"\t\t{GR(1)} = {{")
L.append("\t\t\tisa = PBXGroup;")
L.append("\t\t\tchildren = (")
L.append(f"\t\t\t\t{GR(2)} /* Wingman */,")
L.append(f"\t\t\t\t{GR(3)} /* WingmanKeyboard */,")
L.append(f"\t\t\t\t{GR(4)} /* Products */,")
L.append("\t\t\t);")
L.append("\t\t\tsourceTree = \"<group>\";")
L.append("\t\t};")

L.append(f"\t\t{GR(2)} /* Wingman */ = {{")
L.append("\t\t\tisa = PBXGroup;")
L.append("\t\t\tchildren = (")
for name, path in app_sources:
    L.append(f"\t\t\t\t{file_refs[path]} /* {name} */,")
L.append(f"\t\t\t\t{file_refs['Wingman/Assets.xcassets']} /* Assets.xcassets */,")
L.append(f"\t\t\t\t{file_refs['Wingman/PrivacyInfo.xcprivacy']} /* PrivacyInfo.xcprivacy */,")
L.append(f"\t\t\t\t{file_refs['Wingman/Wingman.entitlements']} /* Wingman.entitlements */,")
L.append("\t\t\t);")
L.append('\t\t\tpath = Wingman;')
L.append("\t\t\tsourceTree = \"<group>\";")
L.append("\t\t};")

L.append(f"\t\t{GR(3)} /* WingmanKeyboard */ = {{")
L.append("\t\t\tisa = PBXGroup;")
L.append("\t\t\tchildren = (")
for name, path in kbd_own_sources:
    L.append(f"\t\t\t\t{file_refs[path]} /* {name} */,")
L.append(f"\t\t\t\t{file_refs['WingmanKeyboard/Info.plist']} /* Info.plist */,")
L.append(f"\t\t\t\t{file_refs['WingmanKeyboard/PrivacyInfo.xcprivacy']} /* PrivacyInfo.xcprivacy */,")
L.append(f"\t\t\t\t{file_refs['WingmanKeyboard/WingmanKeyboard.entitlements']} /* WingmanKeyboard.entitlements */,")
L.append("\t\t\t);")
L.append('\t\t\tpath = WingmanKeyboard;')
L.append("\t\t\tsourceTree = \"<group>\";")
L.append("\t\t};")

L.append(f"\t\t{GR(4)} /* Products */ = {{")
L.append("\t\t\tisa = PBXGroup;")
L.append("\t\t\tchildren = (")
L.append(f"\t\t\t\t{product_app} /* Wingman.app */,")
L.append(f"\t\t\t\t{product_kbd} /* Wingman Keyboard.appex */,")
L.append("\t\t\t);")
L.append('\t\t\tname = Products;')
L.append("\t\t\tsourceTree = \"<group>\";")
L.append("\t\t};")
L.append("/* End PBXGroup section */")
L.append("")

# PBXNativeTarget
L.append("/* Begin PBXNativeTarget section */")
L.append(f"\t\t{app_t} /* Wingman */ = {{")
L.append("\t\t\tisa = PBXNativeTarget;")
L.append(f"\t\t\tbuildConfigurationList = {CL(2)} /* Build configuration list for PBXNativeTarget \"Wingman\" */;")
L.append("\t\t\tbuildPhases = (")
L.append(f"\t\t\t\t{PH(1)} /* Sources */,")
L.append(f"\t\t\t\t{PH(11)} /* Frameworks */,")
L.append(f"\t\t\t\t{PH(2)} /* Resources */,")
L.append(f"\t\t\t\t{PH(4)} /* Embed Foundation Extensions */,")
L.append("\t\t\t);")
L.append("\t\t\tbuildRules = (\n\t\t\t);")
L.append("\t\t\tdependencies = (")
L.append(f"\t\t\t\t{PR(2)} /* PBXTargetDependency */,")
L.append("\t\t\t);")
L.append('\t\t\tname = Wingman;')
L.append(f'\t\t\tproductName = Wingman;')
L.append(f"\t\t\tproductReference = {product_app} /* Wingman.app */;")
L.append('\t\t\tproductType = "com.apple.product-type.application";')
L.append("\t\t};")

L.append(f"\t\t{kbd_t} /* Wingman Keyboard */ = {{")
L.append("\t\t\tisa = PBXNativeTarget;")
L.append(f"\t\t\tbuildConfigurationList = {CL(3)} /* Build configuration list for PBXNativeTarget \"Wingman Keyboard\" */;")
L.append("\t\t\tbuildPhases = (")
L.append(f"\t\t\t\t{PH(5)} /* Sources */,")
L.append(f"\t\t\t\t{PH(12)} /* Frameworks */,")
L.append(f"\t\t\t\t{PH(6)} /* Resources */,")
L.append("\t\t\t);")
L.append("\t\t\tbuildRules = (\n\t\t\t);")
L.append("\t\t\tdependencies = (\n\t\t\t);")
L.append('\t\t\tname = "Wingman Keyboard";')
L.append('\t\t\tproductName = "Wingman Keyboard";')
L.append(f"\t\t\tproductReference = {product_kbd} /* Wingman Keyboard.appex */;")
L.append('\t\t\tproductType = "com.apple.product-type.app-extension";')
L.append("\t\t};")
L.append("/* End PBXNativeTarget section */")
L.append("")

# PBXProject
L.append("/* Begin PBXProject section */")
L.append(f"\t\t{proj_id} /* Project object */ = {{")
L.append("\t\t\tisa = PBXProject;")
L.append("\t\t\tattributes = {")
L.append("\t\t\t\tBuildIndependentTargetsInParallel = 1;")
L.append("\t\t\t\tLastSwiftUpdateCheck = 1600;")
L.append("\t\t\t\tLastUpgradeCheck = 1600;")
L.append("\t\t\t\tTargetAttributes = {")
L.append(f"\t\t\t\t\t{app_t} = {{")
L.append("\t\t\t\t\t\tCreatedOnToolsVersion = 16.0;")
L.append("\t\t\t\t\t};")
L.append(f"\t\t\t\t\t{kbd_t} = {{")
L.append("\t\t\t\t\t\tCreatedOnToolsVersion = 16.0;")
L.append("\t\t\t\t\t};")
L.append("\t\t\t\t};")
L.append("\t\t\t};")
L.append(f"\t\t\tbuildConfigurationList = {CL(1)} /* Build configuration list for PBXProject \"Wingman\" */;")
L.append('\t\t\tcompatibilityVersion = "Xcode 14.0";')
L.append("\t\t\tdevelopmentRegion = zh_CN;")
L.append("\t\t\thasScannedForEncodings = 0;")
L.append("\t\t\tknownRegions = (\n\t\t\t\tzh_CN,\n\t\t\t\ten,\n\t\t\t\tBase,\n\t\t\t);")
L.append(f"\t\t\tmainGroup = {GR(1)};")
L.append(f"\t\t\tproductRefGroup = {GR(4)} /* Products */;")
L.append('\t\t\tprojectDirPath = "";')
L.append('\t\t\tprojectRoot = "";')
L.append("\t\t\ttargets = (")
L.append(f"\t\t\t\t{app_t} /* Wingman */,")
L.append(f"\t\t\t\t{kbd_t} /* Wingman Keyboard */,")
L.append("\t\t\t);")
L.append("\t\t};")
L.append("/* End PBXProject section */")
L.append("")

# PBXResourcesBuildPhase
L.append("/* Begin PBXResourcesBuildPhase section */")
L.append(f"\t\t{PH(2)} /* Resources */ = {{")
L.append("\t\t\tisa = PBXResourcesBuildPhase;")
L.append("\t\t\tbuildActionMask = 2147483647;")
L.append("\t\t\tfiles = (")
for bid in app_res_build:
    L.append(f"\t\t\t\t{bid},")
L.append("\t\t\t);")
L.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
L.append("\t\t};")
L.append(f"\t\t{PH(6)} /* Resources */ = {{")
L.append("\t\t\tisa = PBXResourcesBuildPhase;")
L.append("\t\t\tbuildActionMask = 2147483647;")
L.append("\t\t\tfiles = (")
for bid in kbd_res_build:
    L.append(f"\t\t\t\t{bid},")
L.append("\t\t\t);")
L.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
L.append("\t\t};")
L.append("/* End PBXResourcesBuildPhase section */")
L.append("")

# PBXSourcesBuildPhase
L.append("/* Begin PBXSourcesBuildPhase section */")
L.append(f"\t\t{PH(1)} /* Sources */ = {{")
L.append("\t\t\tisa = PBXSourcesBuildPhase;")
L.append("\t\t\tbuildActionMask = 2147483647;")
L.append("\t\t\tfiles = (")
for bid in app_src_build:
    L.append(f"\t\t\t\t{bid},")
L.append("\t\t\t);")
L.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
L.append("\t\t};")
L.append(f"\t\t{PH(5)} /* Sources */ = {{")
L.append("\t\t\tisa = PBXSourcesBuildPhase;")
L.append("\t\t\tbuildActionMask = 2147483647;")
L.append("\t\t\tfiles = (")
for bid in kbd_src_build:
    L.append(f"\t\t\t\t{bid},")
L.append("\t\t\t);")
L.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
L.append("\t\t};")
L.append("/* End PBXSourcesBuildPhase section */")
L.append("")

# PBXTargetDependency
L.append("/* Begin PBXTargetDependency section */")
L.append(f"\t\t{PR(2)} /* PBXTargetDependency */ = {{")
L.append("\t\t\tisa = PBXTargetDependency;")
L.append(f"\t\t\ttarget = {kbd_t} /* Wingman Keyboard */;")
L.append(f"\t\t\ttargetProxy = {PR(1)} /* PBXContainerItemProxy */;")
L.append("\t\t};")
L.append("/* End PBXTargetDependency section */")
L.append("")

common = '''\t\t\t\tALWAYS_SEARCH_USER_PATHS = NO;
\t\t\t\tCLANG_ENABLE_MODULES = YES;
\t\t\t\tCLANG_ENABLE_OBJC_ARC = YES;
\t\t\t\tENABLE_STRICT_OBJC_MSGSEND = YES;
\t\t\t\tGCC_C_LANGUAGE_STANDARD = gnu17;
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 17.0;
\t\t\t\tSDKROOT = iphoneos;
\t\t\t\tSWIFT_VERSION = 5.0;
'''

def cfg(cid, name, extra_lines):
    return [f"\t\t{cid} /* {name} */ = {{",
            "\t\t\tisa = XCBuildConfiguration;",
            "\t\t\tbuildSettings = {"] + extra_lines + \
           ["\t\t\t};", f"\t\t\tname = {name};", "\t\t};"]

# XCBuildConfiguration
L.append("/* Begin XCBuildConfiguration section */")

proj_debug = common.splitlines() + '''\t\t\t\tDEBUG_INFORMATION_FORMAT = dwarf;
\t\t\t\tENABLE_TESTABILITY = YES;
\t\t\t\tGCC_OPTIMIZATION_LEVEL = 0;
\t\t\t\tGCC_PREPROCESSOR_DEFINITIONS = ( "DEBUG=1", "$(inherited)", );
\t\t\t\tMTL_ENABLE_DEBUG_INFO = INCLUDE_SOURCE;
\t\t\t\tONLY_ACTIVE_ARCH = YES;
\t\t\t\tSWIFT_ACTIVE_COMPILATION_CONDITIONS = "DEBUG $(inherited)";
\t\t\t\tSWIFT_OPTIMIZATION_LEVEL = "-Onone";
'''.splitlines()

proj_release = common.splitlines() + '''\t\t\t\tDEBUG_INFORMATION_FORMAT = "dwarf-with-dsym";
\t\t\t\tENABLE_NS_ASSERTIONS = NO;
\t\t\t\tMTL_ENABLE_DEBUG_INFO = NO;
\t\t\t\tSWIFT_COMPILATION_MODE = wholemodule;
\t\t\t\tVALIDATE_PRODUCT = YES;
'''.splitlines()

app_settings = [
    "\t\t\t\tASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;",
    "\t\t\t\tASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;",
    "\t\t\t\tCODE_SIGN_ENTITLEMENTS = Wingman/Wingman.entitlements;",
    "\t\t\t\tCODE_SIGN_STYLE = Automatic;",
    "\t\t\t\tCURRENT_PROJECT_VERSION = 1;",
    '\t\t\t\tDEVELOPMENT_TEAM = "";',
    "\t\t\t\tGENERATE_INFOPLIST_FILE = YES;",
    '\t\t\t\tINFOPLIST_KEY_CFBundleDisplayName = "军师";',
    "\t\t\t\tINFOPLIST_KEY_UIApplicationSceneManifest_Generation = YES;",
    "\t\t\t\tINFOPLIST_KEY_UIApplicationSupportsIndirectInputEvents = YES;",
    "\t\t\t\tINFOPLIST_KEY_UILaunchScreen_Generation = YES;",
    "\t\t\t\tINFOPLIST_KEY_UISupportedInterfaceOrientations_iPad = \"UIInterfaceOrientationPortrait UIInterfaceOrientationPortraitUpsideDown UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight\";",
    "\t\t\t\tINFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone = UIInterfaceOrientationPortrait;",
    '\t\t\t\tLD_RUNPATH_SEARCH_PATHS = ( "$(inherited)", "@executable_path/Frameworks", );',
    "\t\t\t\tMARKETING_VERSION = 1.0;",
    '\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = com.yourname.wingman;',
    '\t\t\t\tPRODUCT_NAME = "$(TARGET_NAME)";',
    "\t\t\t\tSWIFT_EMIT_LOC_STRINGS = YES;",
    "\t\t\t\tTARGETED_DEVICE_FAMILY = \"1,2\";",
]

kbd_settings = [
    "\t\t\t\tAPPLICATION_EXTENSION_API_ONLY = YES;",
    "\t\t\t\tCODE_SIGN_ENTITLEMENTS = WingmanKeyboard/WingmanKeyboard.entitlements;",
    "\t\t\t\tCODE_SIGN_STYLE = Automatic;",
    "\t\t\t\tCURRENT_PROJECT_VERSION = 1;",
    '\t\t\t\tDEVELOPMENT_TEAM = "";',
    "\t\t\t\tGENERATE_INFOPLIST_FILE = NO;",
    "\t\t\t\tINFOPLIST_FILE = WingmanKeyboard/Info.plist;",
    '\t\t\t\tLD_RUNPATH_SEARCH_PATHS = ( "$(inherited)", "@executable_path/Frameworks", "@executable_path/../../Frameworks", );',
    "\t\t\t\tMARKETING_VERSION = 1.0;",
    '\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = com.yourname.wingman.keyboard;',
    '\t\t\t\tPRODUCT_NAME = "Wingman Keyboard";',
    "\t\t\t\tSKIP_INSTALL = YES;",
    "\t\t\t\tSWIFT_EMIT_LOC_STRINGS = YES;",
    "\t\t\t\tTARGETED_DEVICE_FAMILY = \"1,2\";",
]

L += cfg(CF(1), "Debug", proj_debug)
L += cfg(CF(2), "Release", proj_release)
L += cfg(CF(3), "Debug", app_settings)
L += cfg(CF(4), "Release", app_settings)
L += cfg(CF(5), "Debug", kbd_settings)
L += cfg(CF(6), "Release", kbd_settings)
L.append("/* End XCBuildConfiguration section */")
L.append("")

# XCConfigurationList
L.append("/* Begin XCConfigurationList section */")
def cfglist(cid, label, items):
    out = [f"\t\t{cid} /* Build configuration list for {label} */ = {{",
           "\t\t\tisa = XCConfigurationList;",
           "\t\t\tbuildConfigurations = ("]
    for ref, cname in items:
        out.append(f"\t\t\t\t{ref} /* {cname} */,")
    out += ["\t\t\t);",
            "\t\t\tdefaultConfigurationIsVisible = 0;",
            "\t\t\tdefaultConfigurationName = Release;",
            "\t\t};"]
    return out

L += cfglist(CL(1), 'PBXProject "Wingman"', [(CF(1), "Debug"), (CF(2), "Release")])
L += cfglist(CL(2), 'PBXNativeTarget "Wingman"', [(CF(3), "Debug"), (CF(4), "Release")])
L += cfglist(CL(3), 'PBXNativeTarget "Wingman Keyboard"', [(CF(5), "Debug"), (CF(6), "Release")])
L.append("/* End XCConfigurationList section */")
L.append("")
L.append("\t};")
L.append(f"\trootObject = {proj_id} /* Project object */;")
L.append("}")

text = "\n".join(L) + "\n"

os.makedirs(os.path.dirname(OUT), exist_ok=True)
with open(OUT, "w", encoding="utf-8") as f:
    f.write(text)
print("wrote", OUT, len(text), "bytes")
