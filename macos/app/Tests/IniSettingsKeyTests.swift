// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 108 步（代码整理第 2 步）：共通設定・タイプ別設定の読み書きの入口 `Ini`（IniSettings.swift）。
///
/// - Sources の中の `Ini.<節>.<読み方>("項目名")` を全部拾い、その項目が核心库の設定（＝sakura.ini）にあることを確かめる
///   （項目名を書き間違えると、コンパイルは通って既定値を黙って返すだけなので、ここで見つける）。
/// - `EditorCore.commonSetting`・`setCommonSetting(s)` を直接呼ぶのは `Ini` と設定ウィンドウの `CoreCommonSettingsStore` だけ。
/// - 数・真偽への直し方、項目がないときの既定値、書き込み。
final class IniSettingsKeyTests: XCTestCase {
    override func setUpWithError() throws {
        _ = TestCore.home
    }

    private static var sourcesDirectory: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")
    }

    private static func sources() throws -> [(name: String, text: String)] {
        try FileManager.default.contentsOfDirectory(at: sourcesDirectory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .map { ($0.lastPathComponent, try String(contentsOf: $0, encoding: .utf8)) }
    }

    /// `pattern` の 1 番目のかっこ（節）と 2 番目のかっこ（項目名）を全部
    private static func matches(_ pattern: String, in text: String) throws -> [(String, String)] {
        let regex = try NSRegularExpression(pattern: pattern)
        let whole = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: whole).map { m in
            let group = { (i: Int) in Range(m.range(at: i), in: text).map { String(text[$0]) } ?? "" }
            return (group(1), group(2))
        }
    }

    /// Sources で使っている項目名は全部 sakura.ini にある
    func testEveryKeyUsedInSourcesExists() throws {
        let sections = ["common": "Common", "other": "Other", "macro": "Macro", "folders": "Folders",
                        "statusbar": "Statusbar", "mainMenu": "MainMenu"]
        let call = #"\.(?:string|int|bool|set)\(\s*"([^"\\]+)""#
        var used: [(section: String, key: String, file: String)] = []
        for (name, text) in try Self.sources() where name != "IniSettings.swift" {
            for (section, key) in try Self.matches(#"\bIni\.(\w+)"# + call, in: text) {
                let ini = try XCTUnwrap(sections[section], "\(name)：知らない節 Ini.\(section)")
                used.append((ini, key, name))
            }
            // タイプ別設定：Ini.type(番号)・それを入れた変数 typeSection
            for (_, key) in try Self.matches(#"\b(Ini\.type\([^()]*\)|typeSection)"# + call, in: text) {
                used.append(("Types(0)", key, name))
            }
            // アウトライン解析のドッキングの設定は共通設定かタイプ別設定（OutlineDockSettings.section）
            for (_, key) in try Self.matches(#"\b(section\(typeIndex: \w+\))"# + call, in: text) {
                used.append(("Common", key, name))
                used.append(("Types(0)", key, name))
            }
            for (_, key) in try Self.matches(#"\bIni\.(cachedCommon(?:Int|Bool)?)\(\s*"([^"\\]+)""#, in: text) {
                used.append(("Common", key, name))
            }
        }
        // 項目名を定数・表に入れて渡しているもの
        for key in [WindowBarSettings.toolbarKey, WindowBarSettings.statusBarKey, WindowBarSettings.tabBarKey, MiniMapSettings.key,
                    "bHokanKey_RETURN", "bHokanKey_TAB", "bHokanKey_RIGHT"] {
            used.append(("Common", key, "(定数)"))
        }
        XCTAssertGreaterThan(used.count, 120, "拾えていない（Ini の書き方が変わった？）")
        // アウトライン解析の窓の位置・大きさ（widthOutlineWindow 等）は「位置と大きさを記憶する」のときだけ sakura.ini にある（原版 CShareData_IO）
        let remember = Ini.common.string("bRememberOutlineWindowPos")
        Ini.common.set("bRememberOutlineWindowPos", true)
        defer { if let remember { Ini.common.set("bRememberOutlineWindowPos", remember) } }
        for (section, key, file) in used {
            XCTAssertNotNil(EditorCore.commonSetting(section: section, key: key), "\(file)：[\(section)] に \(key) がない")
        }
    }

    /// 設定を直接読み書きするのは Ini と設定ウィンドウの入れ物だけ
    func testOnlyIniTouchesTheCoreDirectly() throws {
        let allowed: Set<String> = ["IniSettings.swift", "CommonSettingsWindow.swift"]
        for (name, text) in try Self.sources() where !allowed.contains(name) {
            for call in ["EditorCore.commonSetting(", "EditorCore.setCommonSetting(", "EditorCore.setCommonSettings("] {
                XCTAssertFalse(text.contains(call), "\(name)：\(call) は Ini（IniSettings.swift）を通す")
            }
        }
    }

    /// 読み方：文字列・数・真偽、項目がないときの既定値
    func testReadingAndDefaults() {
        let saved = Ini.common.string("bGrepSubFolder")
        defer { if let saved { Ini.common.set("bGrepSubFolder", saved) } }

        XCTAssertTrue(Ini.common.set("bGrepSubFolder", true))
        XCTAssertEqual(Ini.common.string("bGrepSubFolder"), "1")
        XCTAssertEqual(Ini.common.int("bGrepSubFolder"), 1)
        XCTAssertTrue(Ini.common.bool("bGrepSubFolder"))
        XCTAssertTrue(Ini.common.set("bGrepSubFolder", 0))
        XCTAssertFalse(Ini.common.bool("bGrepSubFolder"))
        XCTAssertFalse(Ini.common.bool("bGrepSubFolder", default: true), "項目があれば既定値は使わない")

        // 項目がない
        XCTAssertNil(Ini.common.string("bNoSuchKey"))
        XCTAssertNil(Ini.common.int("bNoSuchKey"))
        XCTAssertEqual(Ini.common.string("bNoSuchKey", default: "x"), "x")
        XCTAssertEqual(Ini.common.int("bNoSuchKey", default: 7), 7)
        XCTAssertFalse(Ini.common.bool("bNoSuchKey"))
        XCTAssertTrue(Ini.common.bool("bNoSuchKey", default: true))
        XCTAssertFalse(Ini.common.set("bNoSuchKey", true), "ない項目は変えない")

        // 文字列の項目は数にならない
        XCTAssertNil(Ini.common.int("szInyouKigou"))
        XCTAssertEqual(Ini.common.int("szInyouKigou", default: 3), 3)
    }

    /// 節：共通設定のほか・タイプ別設定
    func testSections() {
        XCTAssertEqual(Ini.type(0).name, "Types(0)")
        XCTAssertNotNil(Ini.type(0).int("nOutlineSortType"))
        XCTAssertNotNil(Ini.other.int("nDiffFlgOpt"))
        XCTAssertNotNil(Ini.macro.int("nMacroCancelTimer"))
        XCTAssertNotNil(Ini.folders.string("szMACROFOLDER"))
        XCTAssertNotNil(Ini.statusbar.string("DispSelectCountByByte"))
        XCTAssertNotNil(Ini.mainMenu.string("bKeyParentheses"))
        XCTAssertNil(Ini.type(0).string("bGrepSubFolder"), "共通設定の項目はタイプ別設定にない")
    }

    /// 何項かを一度に：一つでもない項目があれば何も変えない
    func testSetSeveral() {
        let saved = Ini.other.string("m_bTagJumpICase")
        defer { if let saved { Ini.other.set("m_bTagJumpICase", saved) } }
        Ini.other.set("m_bTagJumpICase", false)
        XCTAssertFalse(Ini.other.set(["m_bTagJumpICase": "1", "bNoSuchKey": "1"]))
        XCTAssertFalse(Ini.other.bool("m_bTagJumpICase"))
        XCTAssertTrue(Ini.other.set(["m_bTagJumpICase": "1"]))
        XCTAssertTrue(Ini.other.bool("m_bTagJumpICase"))
    }

    /// 覚えておく値（cachedCommon）は set で読み直す
    func testCachedCommonFollowsSet() {
        let saved = Ini.common.string("nRulerHeight")
        defer { if let saved { Ini.common.set("nRulerHeight", saved) } }
        Ini.common.set("nRulerHeight", 15)
        XCTAssertEqual(Ini.cachedCommon("nRulerHeight"), "15")
        Ini.common.set("nRulerHeight", 20)
        XCTAssertEqual(Ini.cachedCommon("nRulerHeight"), "20")
    }
}
