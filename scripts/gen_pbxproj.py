#!/usr/bin/env python3
"""
gen_pbxproj.py — 程序化生成 iPhoneAgent.xcodeproj/project.pbxproj

扫描 iPhoneAgent/ 与 iPhoneAgentTests/ 下的真实 .swift 文件，
生成结构正确的 Xcode 工程（主 target + 测试 target），
规避手拼 pbxproj 的 UUID / 编译阶段错误。

用法: python3 scripts/gen_pbxproj.py
"""
import os
import hashlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APP_REL = "iPhoneAgent"
TEST_REL = "iPhoneAgentTests"
PBX_DIR = os.path.join(ROOT, "iPhoneAgent.xcodeproj")
PBX_PATH = os.path.join(PBX_DIR, "project.pbxproj")

OBJECT_VERSION = 70  # Xcode 16+（与 Xcode 26 兼容，objectVersion 70）


def uid(seed: str) -> str:
    """Deterministic 24-char uppercase hex UUID derived from a seed string."""
    return hashlib.sha1(seed.encode("utf-8")).hexdigest().upper()[:24]


def collect_swift(rel_dir: str):
    out = []
    base = os.path.join(ROOT, rel_dir)
    if not os.path.isdir(base):
        return out
    for dp, _dn, fn in os.walk(base):
        for f in sorted(fn):
            if f.endswith(".swift"):
                full = os.path.join(dp, f)
                rel = os.path.relpath(full, ROOT)
                out.append(rel)
    return sorted(out)


def collect_resources(rel_dir: str):
    """收集需要显式注册的非 .swift 资源：.mlpackage、.xcdatamodeld、CLIP 词表(.json/.txt)。
    .mlpackage 和 .xcdatamodeld 放 Sources 阶段（coremlcompiler/momc 编译）；
    CLIP 词表 .json/.txt 放 Resources 阶段（普通资源打包）。
    注意：.mlpackage 和 .xcdatamodeld 是目录（wrapper），需在遍历时按目录名匹配。
    """
    mlpackages = []
    datamodels = []
    clip_vocab = []
    base = os.path.join(ROOT, rel_dir)
    if not os.path.isdir(base):
        return mlpackages, datamodels, clip_vocab
    for dp, dns, fns in os.walk(base):
        # .mlpackage / .xcdatamodeld 是目录（wrapper），按目录名匹配。
        for d in sorted(dns):
            full = os.path.join(dp, d)
            rel = os.path.relpath(full, ROOT)
            if d.endswith(".mlpackage"):
                mlpackages.append(rel)
            elif d.endswith(".xcdatamodeld"):
                datamodels.append(rel)
        # CLIP 词表是普通文件，按文件名匹配。
        for f in sorted(fns):
            full = os.path.join(dp, f)
            rel = os.path.relpath(full, ROOT)
            if "CLIPVocab" in rel and (f.endswith(".json") or f.endswith(".txt")):
                clip_vocab.append(rel)
    return sorted(mlpackages), sorted(datamodels), sorted(clip_vocab)


# ---- OpenStep plist serializer (no inline comments; Xcode re-adds them) ----

def fmt(val, indent=0):
    pad = "\t" * indent
    if isinstance(val, bool):
        return "YES" if val else "NO"
    if isinstance(val, (int, float)):
        return str(val)
    if isinstance(val, str):
        s = val.replace("\\", "\\\\").replace('"', '\\"')
        return '"' + s + '"'
    if isinstance(val, list):
        if not val:
            return "(\n" + pad + "\t)"
        lines = [pad + "\t" + fmt(item, indent + 1) + "," for item in val]
        return "(\n" + "\n".join(lines) + "\n" + pad + ")"
    if isinstance(val, dict):
        return fmt_dict(val, indent)
    raise TypeError(f"unsupported type {type(val)}")


def fmt_dict(d, indent=0):
    pad = "\t" * indent
    if not d:
        # 空 dict：输出 {\n<pad>}（与 Xcode 生成的空 classes 一致，避免 plutil 解析失败）
        return "{\n" + pad + "}"
    lines = []
    for k, v in d.items():
        lines.append(pad + "\t" + str(k) + " = " + fmt(v, indent + 1) + ";")
    return "{\n" + "\n".join(lines) + "\n" + pad + "}"


def main():
    app_swift = collect_swift(APP_REL)
    test_swift = collect_swift(TEST_REL)

    # ---- Stable UUIDs ----
    main_group = uid("group:main")
    app_group = uid("group:" + APP_REL)
    test_group = uid("group:" + TEST_REL)
    products_group = uid("group:Products")
    proj = uid("project:iPhoneAgent")
    app_target = uid("target:iPhoneAgent")
    test_target = uid("target:iPhoneAgentTests")
    app_product = uid("product:iPhoneAgent.app")
    test_product = uid("product:iPhoneAgentTests.xctest")
    app_src = uid("phase:app-sources")
    app_res = uid("phase:app-resources")
    app_fw = uid("phase:app-frameworks")
    app_script = uid("phase:app-script")  # Run Script: build InfoMap C++ static lib
    test_src = uid("phase:test-sources")
    test_fw = uid("phase:test-frameworks")
    test_dep = uid("dep:test->app")
    test_proxy = uid("proxy:test->app")

    # ---- SPM package references (fixed UUIDs, must be stable for cross-ref) ----
    # 与历史 commit 69b4d88 一致，确保 packageReferences / packageProductDependencies /
    # XCRemoteSwiftPackageReference / XCSwiftPackageProductDependency 四处引用同一 ID。
    pkg_mlx_lm        = "A1B2C3D4E5F6A7B8C9D0E1F2"  # XCRemoteSwiftPackageReference "mlx-swift-lm"
    pkg_transformers  = "F1A2B3C4D5E6F7A8B9C0D1E2"  # XCRemoteSwiftPackageReference "swift-transformers"
    prod_mlx_llm      = "A2B3C4D5E6F7A8B9C0D1E2F3"  # XCSwiftPackageProductDependency "MLXLLM"
    prod_mlx_lm_common = "A3B4C5D6E7F8A9B0C1D2E3F4"  # XCSwiftPackageProductDependency "MLXLMCommon"
    prod_mlx_vlm      = "A7B8C9D0E1F2A3B4C5D6E7F8"  # XCSwiftPackageProductDependency "MLXVLM"
    prod_tokenizers   = "F2A3B4C5D6E7F8A9B0C1D2E3"  # XCSwiftPackageProductDependency "Tokenizers"

    proj_bcl = uid("bcl:project")
    app_bcl = uid("bcl:app")
    test_bcl = uid("bcl:test")
    proj_dbg = uid("xcfg:project-debug")
    proj_rel = uid("xcfg:project-release")
    app_dbg = uid("xcfg:app-debug")
    app_rel = uid("xcfg:app-release")
    test_dbg = uid("xcfg:test-debug")
    test_rel = uid("xcfg:test-release")

    # ---- File references & build files ----
    # app source build files
    app_src_files = []
    app_group_children = []
    for rel in app_swift:
        inner = os.path.relpath(rel, APP_REL)  # relative to iPhoneAgent group
        fref = uid("fileref:" + rel)
        bfile = uid("buildfile:" + rel)
        app_group_children.append(fref)
        app_src_files.append(bfile)
        file_refs[fref] = {
            "isa": "PBXFileReference",
            "lastKnownFileType": "sourcecode.swift",
            "path": inner,
            "sourceTree": "<group>",
        }
        build_files[bfile] = {"isa": "PBXBuildFile", "fileRef": fref}

    # assets (resources)
    assets_rel = os.path.join(APP_REL, "Resources", "Assets.xcassets")
    assets_fref = uid("fileref:" + assets_rel)
    assets_bfile = uid("buildfile:" + assets_rel)
    app_group_children.append(assets_fref)
    file_refs[assets_fref] = {
        "isa": "PBXFileReference",
        "lastKnownFileType": "folder.assetcatalog",
        "path": "Resources/Assets.xcassets",
        "sourceTree": "<group>",
    }
    build_files[assets_bfile] = {"isa": "PBXBuildFile", "fileRef": assets_fref}

    # Info.plist & entitlements (file refs only, referenced via build settings)
    for name in ("Info.plist", "iPhoneAgent.entitlements"):
        rel = os.path.join(APP_REL, "Resources", name)
        fref = uid("fileref:" + rel)
        app_group_children.append(fref)
        file_refs[fref] = {
            "isa": "PBXFileReference",
            "lastKnownFileType": "text.plist.xml" if name.endswith(".plist") else "text.plist.entitlements",
            "path": "Resources/" + name,
            "sourceTree": "<group>",
        }

    # ---- Non-swift resources: .mlpackage, .xcdatamodeld, CLIP vocab ----
    # .mlpackage 和 .xcdatamodeld 放 Sources 阶段（Xcode 用 coremlcompiler/momc 编译）；
    # CLIP 词表(.json/.txt) 放 Resources 阶段（普通资源打包供 Bundle 加载）。
    app_mlpackages, app_datamodels, app_clip_vocab = collect_resources(APP_REL)
    app_extra_src_files = []   # 加入 Sources 阶段的 build files
    app_extra_res_files = []  # 加入 Resources 阶段的 build files

    # .mlpackage → Sources（coremlcompiler 编译为 .mlmodelc）
    for rel in app_mlpackages:
        inner = os.path.relpath(rel, APP_REL)
        fref = uid("fileref:" + rel)
        bfile = uid("buildfile:" + rel)
        app_group_children.append(fref)
        app_extra_src_files.append(bfile)
        file_refs[fref] = {
            "isa": "PBXFileReference",
            "lastKnownFileType": "wrapper.mlpackage",
            "path": inner,
            "sourceTree": "<group>",
        }
        build_files[bfile] = {"isa": "PBXBuildFile", "fileRef": fref}

    # .xcdatamodeld → Sources（momc 编译为 .momd）
    for rel in app_datamodels:
        inner = os.path.relpath(rel, APP_REL)
        fref = uid("fileref:" + rel)
        bfile = uid("buildfile:" + rel)
        app_group_children.append(fref)
        app_extra_src_files.append(bfile)
        file_refs[fref] = {
            "isa": "PBXFileReference",
            "lastKnownFileType": "wrapper.xcdatamodeld",
            "path": inner,
            "sourceTree": "<group>",
        }
        build_files[bfile] = {"isa": "PBXBuildFile", "fileRef": fref}

    # CLIP 词表(.json/.txt) → Resources（普通资源打包）
    for rel in app_clip_vocab:
        inner = os.path.relpath(rel, APP_REL)
        fref = uid("fileref:" + rel)
        bfile = uid("buildfile:" + rel)
        app_group_children.append(fref)
        app_extra_res_files.append(bfile)
        # 根据扩展名设置 lastKnownFileType
        if inner.endswith(".json"):
            ft = "text.json"
        elif inner.endswith(".txt"):
            ft = "text"
        else:
            ft = "file"
        file_refs[fref] = {
            "isa": "PBXFileReference",
            "lastKnownFileType": ft,
            "path": inner,
            "sourceTree": "<group>",
        }
        build_files[bfile] = {"isa": "PBXBuildFile", "fileRef": fref}

    # test source build files
    test_src_files = []
    test_group_children = []
    for rel in test_swift:
        inner = os.path.relpath(rel, TEST_REL)
        fref = uid("fileref:" + rel)
        bfile = uid("buildfile:" + rel)
        test_group_children.append(fref)
        test_src_files.append(bfile)
        file_refs[fref] = {
            "isa": "PBXFileReference",
            "lastKnownFileType": "sourcecode.swift",
            "path": inner,
            "sourceTree": "<group>",
        }
        build_files[bfile] = {"isa": "PBXBuildFile", "fileRef": fref}

    # products
    file_refs[app_product] = {
        "isa": "PBXFileReference",
        "explicitFileType": "wrapper.application",
        "includeInIndex": 0,
        "path": "iPhoneAgent.app",
        "sourceTree": "BUILT_PRODUCTS_DIR",
    }
    file_refs[test_product] = {
        "isa": "PBXFileReference",
        "explicitFileType": "wrapper.cfbundle",
        "includeInIndex": 0,
        "path": "iPhoneAgentTests.xctest",
        "sourceTree": "BUILT_PRODUCTS_DIR",
    }

    objects = {}

    # PBXBuildFile section
    for k, v in build_files.items():
        objects[k] = v

    # PBXFileReference section
    for k, v in file_refs.items():
        objects[k] = v

    # PBXFrameworksBuildPhase (empty)
    objects[app_fw] = {
        "isa": "PBXFrameworksBuildPhase",
        "buildActionMask": 2147483647,
        "files": [],
        "runOnlyForDeploymentPostprocessing": 0,
    }
    objects[test_fw] = {
        "isa": "PBXFrameworksBuildPhase",
        "buildActionMask": 2147483647,
        "files": [],
        "runOnlyForDeploymentPostprocessing": 0,
    }

    # PBXGroup section
    objects[main_group] = {
        "isa": "PBXGroup",
        "children": [app_group, test_group, products_group],
        "sourceTree": "<group>",
    }
    objects[app_group] = {
        "isa": "PBXGroup",
        "children": app_group_children,
        "path": APP_REL,
        "sourceTree": "<group>",
    }
    objects[test_group] = {
        "isa": "PBXGroup",
        "children": test_group_children,
        "path": TEST_REL,
        "sourceTree": "<group>",
    }
    objects[products_group] = {
        "isa": "PBXGroup",
        "children": [app_product, test_product],
        "name": "Products",
        "sourceTree": "<group>",
    }

    # PBXNativeTarget section
    objects[app_target] = {
        "isa": "PBXNativeTarget",
        "buildConfigurationList": app_bcl,
        "buildPhases": [app_script, app_src, app_res, app_fw],
        "buildRules": [],
        "dependencies": [],
        "name": "iPhoneAgent",
        "packageProductDependencies": [
            prod_mlx_llm,
            prod_mlx_lm_common,
            prod_mlx_vlm,
            prod_tokenizers,
        ],
        "productName": "iPhoneAgent",
        "productReference": app_product,
        "productType": "com.apple.product-type.application",
    }
    objects[test_target] = {
        "isa": "PBXNativeTarget",
        "buildConfigurationList": test_bcl,
        "buildPhases": [test_src, test_fw],
        "buildRules": [],
        "dependencies": [test_dep],
        "name": "iPhoneAgentTests",
        "productName": "iPhoneAgentTests",
        "productReference": test_product,
        "productType": "com.apple.product-type.bundle.unit-test",
    }

    # PBXProject section
    objects[proj] = {
        "isa": "PBXProject",
        "attributes": {
            "BuildIndependentTargetsInParallel": True,
            "LastSwiftMigration": 1700,
            "TargetAttributes": {
                test_target: {"TestTargetID": app_target},
            },
        },
        "buildConfigurationList": proj_bcl,
        "compatibilityVersion": "Xcode 15.0",
        "developmentRegion": "en",
        "hasScannedForEncodings": 0,
        "knownRegions": ["en", "Base", "zh-Hans"],
        "mainGroup": main_group,
        "packageReferences": [pkg_mlx_lm, pkg_transformers],
        "productRefGroup": products_group,
        "projectDirPath": "",
        "projectRoot": "",
        "targets": [app_target, test_target],
    }

    # PBXResourcesBuildPhase
    objects[app_res] = {
        "isa": "PBXResourcesBuildPhase",
        "buildActionMask": 2147483647,
        "files": [assets_bfile] + app_extra_res_files,
        "runOnlyForDeploymentPostprocessing": 0,
    }

    # PBXSourcesBuildPhase
    objects[app_src] = {
        "isa": "PBXSourcesBuildPhase",
        "buildActionMask": 2147483647,
        "files": app_src_files + app_extra_src_files,
        "runOnlyForDeploymentPostprocessing": 0,
    }
    objects[test_src] = {
        "isa": "PBXSourcesBuildPhase",
        "buildActionMask": 2147483647,
        "files": test_src_files,
        "runOnlyForDeploymentPostprocessing": 0,
    }

    # PBXShellScriptBuildPhase: 编译 InfoMap C++ 静态库（libinfomapcluster.a）
    # 在 Sources 之前运行，产物放 BUILT_PRODUCTS_DIR 供 OTHER_LDFLAGS=-linfomapcluster 链接。
    objects[app_script] = {
        "isa": "PBXShellScriptBuildPhase",
        "buildActionMask": 2147483647,
        "files": [],
        "inputPaths": [],
        "name": "Build InfoMap C++ Library",
        "outputPaths": ["$(BUILT_PRODUCTS_DIR)/libinfomapcluster.a"],
        "runOnlyForDeploymentPostprocessing": 0,
        "shellPath": "/bin/sh",
        "shellScript": "sh \"${SRCROOT}/iPhoneAgent/Photo/Clustering/InfoMapLib/build_infomap.sh\"\n",
    }

    # PBXTargetDependency + PBXContainerItemProxy
    objects[test_dep] = {
        "isa": "PBXTargetDependency",
        "target": app_target,
        "targetProxy": test_proxy,
    }
    objects[test_proxy] = {
        "isa": "PBXContainerItemProxy",
        "containerPortal": proj,
        "proxyType": 1,
        "remoteGlobalIDString": app_target,
        "remoteInfo": "iPhoneAgent",
    }

    # XCRemoteSwiftPackageReference section
    # mlx-swift-lm: 提供 MLXLLM / MLXLMCommon / MLXVLM 三个产品（端侧 LLM/VLM 推理）。
    objects[pkg_mlx_lm] = {
        "isa": "XCRemoteSwiftPackageReference",
        "repositoryURL": "https://github.com/ml-explore/mlx-swift-lm",
        "requirement": {
            "branch": "main",
            "kind": "branch",
        },
    }
    # swift-transformers: 提供 Tokenizers 产品（BPE 分词，Gemma/Qwen 共用）。
    objects[pkg_transformers] = {
        "isa": "XCRemoteSwiftPackageReference",
        "repositoryURL": "https://github.com/huggingface/swift-transformers",
        "requirement": {
            "branch": "main",
            "kind": "branch",
        },
    }

    # XCSwiftPackageProductDependency section
    objects[prod_mlx_llm] = {
        "isa": "XCSwiftPackageProductDependency",
        "package": pkg_mlx_lm,
        "productName": "MLXLLM",
    }
    objects[prod_mlx_lm_common] = {
        "isa": "XCSwiftPackageProductDependency",
        "package": pkg_mlx_lm,
        "productName": "MLXLMCommon",
    }
    objects[prod_mlx_vlm] = {
        "isa": "XCSwiftPackageProductDependency",
        "package": pkg_mlx_lm,
        "productName": "MLXVLM",
    }
    objects[prod_tokenizers] = {
        "isa": "XCSwiftPackageProductDependency",
        "package": pkg_transformers,
        "productName": "Tokenizers",
    }

    # XCBuildConfiguration
    project_settings_dbg = {
        "ALWAYS_SEARCH_USER_PATHS": False,
        "CLANG_ANALYZER_NONNULL": True,
        "CLANG_ANALYZER_NUMBER_OBJECT_CONVERSION": "YES_AGGRESSIVE",
        "CLANG_CXX_LANGUAGE_STANDARD": "gnu++20",
        "CLANG_ENABLE_MODULES": True,
        "CLANG_ENABLE_OBJC_ARC": True,
        "CLANG_ENABLE_OBJC_WEAK": True,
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
        "DEBUG_INFORMATION_FORMAT": "dwarf",
        "ENABLE_STRICT_OBJC_MSGSEND": True,
        "ENABLE_TESTABILITY": True,
        "ENABLE_USER_SCRIPT_SANDBOXING": False,
        "GCC_C_LANGUAGE_STANDARD": "gnu17",
        "GCC_NO_COMMON_BLOCKS": True,
        "GCC_PREPROCESSOR_DEFINITIONS": ["DEBUG=1", "$(inherited)"],
        "GCC_WARN_64_TO_32_BIT_CONVERSION": True,
        "GCC_WARN_ABOUT_RETURN_TYPE": "YES_ERROR",
        "GCC_WARN_UNDECLARED_SELECTOR": True,
        "GCC_WARN_UNINITIALIZED_AUTOS": "YES_AGGRESSIVE",
        "GCC_WARN_UNUSED_FUNCTION": True,
        "GCC_WARN_UNUSED_VARIABLE": True,
        "IPHONEOS_DEPLOYMENT_TARGET": "17.0",
        "LOCALIZATION_PREFERS_STRING_CATALOGS": True,
        "MTL_ENABLE_DEBUG_INFO": "INCLUDE_SOURCE",
        "MTL_FAST_MATH": True,
        "SDKROOT": "iphoneos",
        "SWIFT_ACTIVE_COMPILATION_CONDITIONS": ["DEBUG", "$(inherited)"],
        "SWIFT_OPTIMIZATION_LEVEL": "-Onone",
        "SWIFT_STRICT_CONCURRENCY": "minimal",
        "SWIFT_VERSION": "5.9",
        "ENABLE_BITCODE": False,
    }
    project_settings_rel = dict(project_settings_dbg)
    project_settings_rel.update({
        "DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym",
        "ENABLE_TESTABILITY": False,
        "MTL_ENABLE_DEBUG_INFO": False,
        "SWIFT_ACTIVE_COMPILATION_CONDITIONS": ["$(inherited)"],
        "SWIFT_OPTIMIZATION_LEVEL": "-O",
    })

    app_settings_dbg = {
        "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
        "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor",
        "ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS": True,
        "CODE_SIGN_ENTITLEMENTS": APP_REL + "/Resources/iPhoneAgent.entitlements",
        "CODE_SIGN_STYLE": "Automatic",
        "CURRENT_PROJECT_VERSION": "1",
        "ENABLE_TESTABILITY": True,
        "GENERATE_INFOPLIST_FILE": False,
        "INFOPLIST_FILE": APP_REL + "/Resources/Info.plist",
        "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks"],
        "MARKETING_VERSION": "1.0",
        "OTHER_LDFLAGS": ["-linfomapcluster", "-lc++"],
        "PRODUCT_BUNDLE_IDENTIFIER": "com.example.iPhoneAgent",
        "PRODUCT_NAME": "$(TARGET_NAME)",
        "SWIFT_EMIT_LOC_STRINGS": True,
        "SWIFT_OBJC_BRIDGING_HEADER": APP_REL + "/Photo/Clustering/InfoMapBridge.h",
        "HEADER_SEARCH_PATHS": ["$(SRCROOT)/" + APP_REL + "/Photo/Clustering/InfoMapLib"],
        "SWIFT_STRICT_CONCURRENCY": "minimal",
        "SWIFT_VERSION": "5.9",
        "TARGETED_DEVICE_FAMILY": "1,2",
        "ENABLE_BITCODE": False,
    }
    app_settings_rel = dict(app_settings_dbg)
    app_settings_rel["ENABLE_TESTABILITY"] = False

    test_settings = {
        "ALWAYS_EMBED_SWIFT_STANDARD_LIBRARIES": True,
        "BUNDLE_LOADER": "$(TEST_HOST)",
        "CODE_SIGN_STYLE": "Automatic",
        "CURRENT_PROJECT_VERSION": "1",
        "GENERATE_INFOPLIST_FILE": True,
        "IPHONEOS_DEPLOYMENT_TARGET": "17.0",
        "MARKETING_VERSION": "1.0",
        "PRODUCT_BUNDLE_IDENTIFIER": "com.example.iPhoneAgentTests",
        "PRODUCT_NAME": "$(TARGET_NAME)",
        "SWIFT_STRICT_CONCURRENCY": "minimal",
        "SWIFT_VERSION": "5.9",
        "TARGETED_DEVICE_FAMILY": "1,2",
        "TEST_HOST": "$(BUILT_PRODUCTS_DIR)/iPhoneAgent.app/$(BUNDLE_EXECUTABLE)",
        "ENABLE_BITCODE": False,
    }
    test_settings_rel = dict(test_settings)

    objects[proj_dbg] = {"isa": "XCBuildConfiguration", "buildSettings": project_settings_dbg, "name": "Debug"}
    objects[proj_rel] = {"isa": "XCBuildConfiguration", "buildSettings": project_settings_rel, "name": "Release"}
    objects[app_dbg] = {"isa": "XCBuildConfiguration", "buildSettings": app_settings_dbg, "name": "Debug"}
    objects[app_rel] = {"isa": "XCBuildConfiguration", "buildSettings": app_settings_rel, "name": "Release"}
    objects[test_dbg] = {"isa": "XCBuildConfiguration", "buildSettings": test_settings, "name": "Debug"}
    objects[test_rel] = {"isa": "XCBuildConfiguration", "buildSettings": test_settings_rel, "name": "Release"}

    # XCConfigurationList
    objects[proj_bcl] = {
        "isa": "XCConfigurationList",
        "buildConfigurations": [proj_dbg, proj_rel],
        "defaultConfigurationIsVisible": 0,
        "defaultConfigurationName": "Release",
    }
    objects[app_bcl] = {
        "isa": "XCConfigurationList",
        "buildConfigurations": [app_dbg, app_rel],
        "defaultConfigurationIsVisible": 0,
        "defaultConfigurationName": "Release",
    }
    objects[test_bcl] = {
        "isa": "XCConfigurationList",
        "buildConfigurations": [test_dbg, test_rel],
        "defaultConfigurationIsVisible": 0,
        "defaultConfigurationName": "Release",
    }

    # ---- Assemble root ----
    root = {
        "archiveVersion": 1,
        "classes": {},
        "objectVersion": OBJECT_VERSION,
        "objects": objects,
        "rootObject": proj,
    }

    content = (
        "// !$*UTF8*$!\n"
        + fmt(root)
        + "\n"
    )

    os.makedirs(PBX_DIR, exist_ok=True)
    with open(PBX_PATH, "w", encoding="utf-8") as f:
        f.write(content)

    print(f"Wrote {PBX_PATH}")
    print(f"  app sources : {len(app_src_files)}")
    print(f"  test sources: {len(test_src_files)}")
    print(f"  objects     : {len(objects)}")


# module-level dicts reused during build
file_refs = {}
build_files = {}

if __name__ == "__main__":
    main()
