// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import Foundation
import XCTest

/// 第 52 步：隐私清单（Resources/PrivacyInfo.xcprivacy）。
///
/// - 不跟踪、不收集数据；
/// - 源代码（App、桥接层、平台层、核心库、原版的 sakura_core）里用到的「需要说明理由的 API」的种类与清单一致，
///   理由是 Apple 为这个种类定的代码；
/// - App 不连网（不收集数据的前提）。
final class PrivacyManifestTests: XCTestCase {
    static var root: URL { LicenseTests.root }

    static func manifest() throws -> [String: Any] {
        let data = try Data(contentsOf: root.appendingPathComponent("macos/app/Resources/PrivacyInfo.xcprivacy"))
        return try XCTUnwrap(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    /// 清单里的「种类 → 理由」
    static func declared() throws -> [String: [String]] {
        let types = try XCTUnwrap(try manifest()["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        var result: [String: [String]] = [:]
        for type in types {
            let name = try XCTUnwrap(type["NSPrivacyAccessedAPIType"] as? String)
            XCTAssertNil(result[name], "重复：\(name)")
            result[name] = try XCTUnwrap(type["NSPrivacyAccessedAPITypeReasons"] as? [String])
        }
        return result
    }

    /// Apple 的「需要说明理由的 API」（https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api）。
    /// 种类 → (API 的名字, 可以用的理由)
    static let requiredReasonAPIs: [String: (apis: [String], reasons: Set<String>)] = [
        "NSPrivacyAccessedAPICategoryFileTimestamp": (
            ["creationDate", "modificationDate", "fileModificationDate", "contentModificationDateKey", "creationDateKey",
             "getattrlist", "getattrlistbulk", "fgetattrlist", "stat", "fstat", "fstatat", "lstat", "getattrlistat"],
            ["DDA9.1", "C617.1", "3B52.1", "0A2A.1"]),
        "NSPrivacyAccessedAPICategorySystemBootTime": (
            ["systemUptime", "mach_absolute_time"],
            ["35F9.1", "8FFB.1", "3D61.1"]),
        "NSPrivacyAccessedAPICategoryDiskSpace": (
            ["volumeAvailableCapacityKey", "volumeAvailableCapacityForImportantUsageKey", "volumeAvailableCapacityForOpportunisticUsageKey",
             "volumeTotalCapacityKey", "systemFreeSize", "systemSize", "statfs", "statvfs", "fstatfs", "fstatvfs"],
            ["85F4.1", "E174.1", "7D9E.1", "B728.1"]),
        "NSPrivacyAccessedAPICategoryActiveKeyboards": (
            ["activeInputModes"],
            ["3EC4.1", "54BD.1"]),
        "NSPrivacyAccessedAPICategoryUserDefaults": (
            ["UserDefaults", "NSUserDefaults", "CFPreferencesCopyAppValue", "CFPreferencesSetAppValue"],
            ["CA92.1", "1C8F.1", "C56D.1", "AC6B.1"]),
    ]

    /// 扫描的源代码（编进 App 的代码。sakura_core 里只在 Windows 编的部分也一起扫，宁可多报）
    static let sourceFolders = ["macos/app/Sources", "macos/bridge/src", "macos/bridge/include", "macos/platform/src",
                                "macos/platform/include", "macos/core/src", "macos/core/api", "macos/thirdparty", "sakura_core",
                                "externals/Onigmo", "externals/bregonig/src", "externals/cmigemo/src"]

    /// 去掉注释（// 和 /* */）。字符串里的 // 后面也去掉了，只会少报 URL 后面的代码，可以接受
    static func stripComments(_ text: String) -> String {
        var s = text.replacingOccurrences(of: #"/\*[\s\S]*?\*/"#, with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: #"//[^\n]*"#, with: "", options: .regularExpression)
        return s
    }

    /// 源代码里用到的种类 → 用到的地方（文件: API）
    static func usedCategories() throws -> [String: [String]] {
        var result: [String: [String]] = [:]
        let extensions: Set<String> = ["swift", "c", "cpp", "h", "hpp", "m", "mm"]
        var count = 0
        for folder in sourceFolders {
            let base = root.appendingPathComponent(folder)
            guard let enumerator = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil) else {
                XCTFail("没有 \(folder)（子模块：git submodule update --init externals/Onigmo externals/bregonig externals/cmigemo）")
                continue
            }
            for case let url as URL in enumerator where extensions.contains(url.pathExtension) {
                // Onigmo 的 sample・Windows 用（编进 App 的只有根目录的 .c 和 enc/）
                if folder == "externals/Onigmo" && (url.path.contains("/sample/") || url.path.contains("/win32/") || url.path.contains("/tool/")) { continue }
                guard let data = try? Data(contentsOf: url) else { continue }
                let text = String(decoding: data, as: UTF8.self)
                let code = stripComments(text)
                count += 1
                for (category, entry) in requiredReasonAPIs {
                    for api in entry.apis {
                        // C 的函数是「名字(」，Swift・Objective-C 的属性・类型是单词
                        let isFunction = api.first?.isLowercase == true && !api.hasSuffix("Key") && !["creationDate", "modificationDate", "fileModificationDate", "systemUptime", "systemFreeSize", "systemSize", "activeInputModes"].contains(api)
                        let pattern = isFunction ? #"(?<![A-Za-z0-9_])"# + api + #"\s*\("# : #"(?<![A-Za-z0-9_])"# + api + #"(?![A-Za-z0-9_])"#
                        if code.range(of: pattern, options: .regularExpression) != nil {
                            result[category, default: []].append("\(url.path.replacingOccurrences(of: root.path + "/", with: "")): \(api)")
                        }
                    }
                }
            }
        }
        XCTAssertGreaterThan(count, 500, "扫描的文件太少")
        return result
    }

    func testNoTrackingNoDataCollection() throws {
        let manifest = try Self.manifest()
        XCTAssertEqual(manifest["NSPrivacyTracking"] as? Bool, false)
        XCTAssertEqual((manifest["NSPrivacyTrackingDomains"] as? [Any])?.count, 0)
        XCTAssertEqual((manifest["NSPrivacyCollectedDataTypes"] as? [Any])?.count, 0, "不收集数据（App 隐私标签：不收集数据）")
        XCTAssertEqual(Set(manifest.keys), ["NSPrivacyTracking", "NSPrivacyTrackingDomains", "NSPrivacyCollectedDataTypes", "NSPrivacyAccessedAPITypes"])
    }

    /// 清单的种类 = 源代码里用到的种类；理由是这个种类的代码
    func testDeclaredAPIsMatchSources() throws {
        let declared = try Self.declared()
        let used = try Self.usedCategories()
        for (category, places) in used where declared[category] == nil {
            XCTFail("清单里没有 \(category)：\(places.prefix(5).joined(separator: "、"))")
        }
        for category in declared.keys where used[category] == nil {
            XCTFail("清单里有 \(category)，源代码里没用到（删掉）")
        }
        for (category, reasons) in declared {
            let allowed = try XCTUnwrap(Self.requiredReasonAPIs[category]?.reasons, "不认识的种类 \(category)")
            XCTAssertFalse(reasons.isEmpty, category)
            XCTAssertEqual(Set(reasons).subtracting(allowed), [], "\(category) 的理由不对")
        }
        // 目前的结果（变了时确认理由也对）
        XCTAssertEqual(Set(used.keys), ["NSPrivacyAccessedAPICategoryUserDefaults", "NSPrivacyAccessedAPICategoryFileTimestamp",
                                        "NSPrivacyAccessedAPICategorySystemBootTime"])
        XCTAssertNil(used["NSPrivacyAccessedAPICategoryDiskSpace"], "磁盘空间的 API（statfs 等）没有能申报的理由：IsLocalDrive 用 CoreFoundation")
    }

    /// 扫描本身能找到（测试的测试）
    func testScannerFindsAPIs() {
        let code = Self.stripComments("// statfs(x)\nlet a = UserDefaults.standard\n/* stat(p) */ fstat(fd, &st)\nmy_stat(1); xstatfs(2)")
        XCTAssertFalse(code.contains("statfs(x)"))
        XCTAssertTrue(code.contains("fstat(fd"))
        XCTAssertFalse(code.contains("stat(p)"))
    }

    /// App 不连网：不用 URLSession・Network 框架・socket（帮助的网页链接用浏览器打开）
    func testAppDoesNotUseNetwork() throws {
        let patterns = [#"\bURLSession\b"#, #"\bNSURLConnection\b"#, #"\bNWConnection\b"#, #"\bNWPathMonitor\b"#, #"import Network\b"#,
                        #"(?<![A-Za-z0-9_])socket\s*\("#, #"(?<![A-Za-z0-9_])getaddrinfo\s*\("#, #"\bCFSocket"#, #"\bCFStream"#,
                        #"Data\(contentsOf:\s*URL\(string:"#, #"\bload\(URLRequest"#]
        var problems: [String] = []
        for folder in ["macos/app/Sources", "macos/bridge/src", "macos/platform/src", "macos/core/src"] {
            let base = Self.root.appendingPathComponent(folder)
            for case let url as URL in FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil)! where ["swift", "cpp", "mm", "h"].contains(url.pathExtension) {
                let code = Self.stripComments(String(decoding: try Data(contentsOf: url), as: UTF8.self))
                for pattern in patterns where code.range(of: pattern, options: .regularExpression) != nil {
                    problems.append("\(url.lastPathComponent): \(pattern)")
                }
            }
        }
        XCTAssertEqual(problems, [])
    }

    /// App（测试的宿主不是 App，这里看 project.yml）：清单在 Resources 里，被放进 App
    func testManifestIsBundled() throws {
        let project = try String(contentsOf: Self.root.appendingPathComponent("macos/app/project.yml"), encoding: .utf8)
        XCTAssertTrue(project.contains("- path: Resources\r\n        buildPhase: resources") || project.contains("- path: Resources\n        buildPhase: resources"),
                      "Resources 文件夹的文件都放进 App（PrivacyInfo.xcprivacy 也是）")
        let excludes = project.components(separatedBy: .newlines).filter { $0.contains("xcprivacy") }
        XCTAssertEqual(excludes, [], "没有把清单除外")
    }
}
