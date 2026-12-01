// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import CoreText
import XCTest

/// App に同梱する更紗黒体 Mono SC（2026-12-01。BundledFonts.swift）：系统不用下载，马上能用
final class BundledFontTests: XCTestCase {
    /// 仓库的根目录
    private static var root: URL { LicenseTests.root }

    /// 字体文件和许可证在 App（这里是测试的 bundle）的 Fonts/ 里
    func testFontFilesAreBundled() throws {
        for file in BundledFonts.files {
            let url = try XCTUnwrap(BundledFonts.url(file), "bundle 里没有 Fonts/\(file)")
            let size = try XCTUnwrap(try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int)
            XCTAssertGreaterThan(size, 1_000_000, file)
            // 与仓库里的文件相同
            let original = Self.root.appendingPathComponent("macos/app/Resources/Fonts/\(file)")
            XCTAssertEqual(try Data(contentsOf: url), try Data(contentsOf: original), file)
        }
        let license = try XCTUnwrap(L10n.bundle.resourceURL?.appendingPathComponent("Fonts/\(BundledFonts.licenseFile)"))
        XCTAssertTrue(try String(contentsOf: license, encoding: .utf8).contains("SIL Open Font License, Version 1.1"), "OFL は字体と一緒に配布する")
        // 「ライセンス情報」の原文も同じ
        XCTAssertEqual(try Data(contentsOf: license),
                       try Data(contentsOf: Self.root.appendingPathComponent("macos/app/Resources/Licenses/SarasaGothic-LICENSE.txt")))
        // 文件夹里没有多余的文件
        let present = Set(try FileManager.default.contentsOfDirectory(atPath: Self.root.appendingPathComponent("macos/app/Resources/Fonts").path))
        XCTAssertEqual(present, Set(BundledFonts.files + [BundledFonts.licenseFile]))
    }

    /// 每个文件里的字体就是那个 PostScript 名（常规体・粗体）
    func testFontFilesHaveExpectedNames() throws {
        for (file, name) in zip(BundledFonts.files, BundledFonts.postScriptNames) {
            let url = try XCTUnwrap(BundledFonts.url(file))
            let descriptors = try XCTUnwrap(CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor])
            let names = descriptors.compactMap { CTFontDescriptorCopyAttribute($0, kCTFontNameAttribute) as? String }
            XCTAssertEqual(names, [name], file)
        }
        XCTAssertEqual(BundledFonts.postScriptNames.first, EditorTextView.defaultFontName)
    }

    /// 登记后常规体・粗体都能用，默认字体就是更紗黒体（不用下载）
    func testRegisterMakesDefaultFontAvailable() throws {
        BundledFonts.register()
        for name in BundledFonts.postScriptNames {
            XCTAssertTrue(EditorTextView.isFontInstalled(name), name)
        }
        XCTAssertEqual(BundledFonts.register(), 0, "已经登记过的不再登记")
        XCTAssertEqual(EditorTextView.availableDefaultFontName, EditorTextView.defaultFontName)
        let regular = try XCTUnwrap(NSFont(name: EditorTextView.defaultFontName, size: 14))
        let bold = NSFontManager.shared.convert(regular, toHaveTrait: .boldFontMask)
        XCTAssertEqual(bold.fontName, "Sarasa-Mono-SC-Bold", "粗体（语法高亮）也用同梱的粗体")
        XCTAssertEqual(EditorTextView.boldFont(of: regular).fontName, "Sarasa-Mono-SC-Bold")
    }

    /// App 启动时系统登记 Contents/Resources/Fonts/（Info.plist 的 ATSApplicationFontsPath）
    func testInfoPlistRegistersFontsFolder() throws {
        let data = try Data(contentsOf: Self.root.appendingPathComponent("macos/app/Config/Info.plist"))
        let plist = try XCTUnwrap(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        XCTAssertEqual(plist["ATSApplicationFontsPath"] as? String, "Fonts")
    }
}
