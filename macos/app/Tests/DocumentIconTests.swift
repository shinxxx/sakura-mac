// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import XCTest

/// 2026-12-05：把 Sakura 设为默认打开方式的文件，Finder 里显示 Sakura 的文档图标
/// （原版 Windows 版：关联的文件显示 sakura.exe 的图标）。
/// 系统用 App 图标（CFBundleIconName = AppIcon）生成文档图标。
/// 装好的 App 上的实际图标由 install-app.sh 的 check-doc-icon 检查（只在用户的 Mac 上）。
final class DocumentIconTests: XCTestCase {
    private static func infoPlist() throws -> [String: Any] {
        let data = try Data(contentsOf: LicenseTests.root.appendingPathComponent("macos/app/Config/Info.plist"))
        return try XCTUnwrap(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    /// 每种文档类型都让系统生成文档图标
    func testEveryDocumentTypeHasSystemGeneratedIcon() throws {
        let plist = try Self.infoPlist()
        let types = try XCTUnwrap(plist["CFBundleDocumentTypes"] as? [[String: Any]])
        XCTAssertFalse(types.isEmpty)
        for type in types {
            let name = type["CFBundleTypeName"] as? String ?? "?"
            XCTAssertEqual((type["CFBundleTypeIconSystemGenerated"] as? NSNumber)?.intValue, 1, "\(name)：缺 CFBundleTypeIconSystemGenerated")
            // 有这个键时系统不用 CFBundleTypeIconFile，两个都写容易误会
            XCTAssertNil(type["CFBundleTypeIconFile"], name)
            XCTAssertNil(type["CFBundleTypeIconFiles"], name)
        }
        // 文本文件也在里面（默认打开方式设成 Sakura 的就是这些）
        let utis = types.flatMap { $0["LSItemContentTypes"] as? [String] ?? [] }
        XCTAssertTrue(utis.contains("public.plain-text"))
    }

    /// 生成文档图标用的 App 图标在 Asset Catalog 里，各个尺寸都有
    func testAppIconExistsForGeneratedDocumentIcon() throws {
        let plist = try Self.infoPlist()
        XCTAssertEqual(plist["CFBundleIconName"] as? String, "AppIcon")
        let dir = LicenseTests.root.appendingPathComponent("macos/app/Resources/Assets.xcassets/AppIcon.appiconset")
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: dir.appendingPathComponent("Contents.json"))) as? [String: Any])
        let images = try XCTUnwrap(json["images"] as? [[String: Any]])
        let files = images.compactMap { $0["filename"] as? String }
        XCTAssertEqual(files.count, 10)
        for file in files {
            XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent(file).path), file)
        }
    }
}
