// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import EditorBridge
import Foundation

/// 第 108 步（代码整理第 2 步）：共通設定・タイプ別設定を読み書きするただ一つの入口。
///
/// 節・項目名は sakura.ini と同じ（例：`Ini.common.bool("bIsFreeCursorMode")`、`Ini.type(0).int("nOutlineSortType")`）。
/// 値の形は sakura.ini の書き方（数値は 10 進、真偽は 0／1、文字列はそのまま。核心库 GetCommonSetting）。
/// 画面の各所で `EditorCore.commonSetting(section:key:)` を直接呼んで文字列を数・真偽に直していたのを、ここに集めた：
/// - 数・真偽への直し方と、項目がないとき（核心库が始まっていないテスト等）の既定値は一か所。
/// - 項目名を書き間違えても気付けるように、`IniSettingsKeyTests` が Sources の中の `Ini.<節>.<読み方>("項目名")` を全部拾い、
///   その項目が核心库の設定（＝sakura.ini）にあることを確かめる。項目名は文字列リテラルで書くこと。
///
/// 共通設定・タイプ別設定のウィンドウは、開いたときに写して OK で書き戻すので `CommonSettingsStore`（CommonSettingsWindow.swift）を使う。
enum Ini {
    /// sakura.ini の一つの節
    struct Section {
        let name: String

        /// 値そのまま（項目がなければ nil）
        func string(_ key: String) -> String? {
            EditorCore.commonSetting(section: name, key: key)
        }

        func string(_ key: String, default fallback: String) -> String {
            string(key) ?? fallback
        }

        /// 数（項目がない・数でないとき nil）
        func int(_ key: String) -> Int? {
            string(key).flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        }

        func int(_ key: String, default fallback: Int) -> Int {
            int(key) ?? fallback
        }

        /// 真偽（0 以外が true。項目がない・数でないときは fallback）
        func bool(_ key: String, default fallback: Bool = false) -> Bool {
            int(key).map { $0 != 0 } ?? fallback
        }

        /// 一項を変える（sakura.ini のこの項を変えて読み込んだのと同じ。項目がなければ false で何も変えない）
        @discardableResult
        func set(_ key: String, _ value: String) -> Bool {
            MiniMapSettings.forget()
            return EditorCore.setCommonSetting(value, section: name, key: key)
        }

        @discardableResult
        func set(_ key: String, _ value: Int) -> Bool {
            set(key, String(value))
        }

        @discardableResult
        func set(_ key: String, _ value: Bool) -> Bool {
            set(key, value ? "1" : "0")
        }

        /// 同じ節の何項かを一度に変える（一つでもだめなら何も変えず false）
        @discardableResult
        func set(_ values: [String: String]) -> Bool {
            EditorCore.setCommonSettings(values, section: name)
        }
    }

    /// 共通設定（[Common]）
    static let common = Section(name: "Common")
    /// [Other]（タグジャンプ・DIFF のオプション等）
    static let other = Section(name: "Other")
    /// [Macro]
    static let macro = Section(name: "Macro")
    /// [Folders]
    static let folders = Section(name: "Folders")
    /// [Statusbar]
    static let statusbar = Section(name: "Statusbar")
    /// [MainMenu]
    static let mainMenu = Section(name: "MainMenu")

    /// タイプ別設定（[Types(N)]。0 は「基本」）
    static func type(_ index: Int) -> Section {
        Section(name: "Types(\(index))")
    }

    // MARK: - 覚えておく値（第 81 步）

    /// 共通設定（Common 節）の値を覚えておく。EditorCore.commonSetting は毎回共通設定の全部を書き出してから一つ取り出すので遅く、
    /// 編集・描画のたびに呼ぶもの（ルーラーの高さ、キャレットの種類）がマクロの命令 1 回の時間の大半を占めていた。
    /// set・起動・終了で設定が変わり得たら（commonSettingsGeneration が変わったら）読み直す。
    /// 設定画面（set）以外で変わる項目には使わない
    private static var commonCache: (generation: Int, values: [String: String?]) = (-1, [:])

    static func cachedCommon(_ key: String) -> String? {
        let generation = EditorCore.commonSettingsGeneration
        if commonCache.generation != generation { commonCache = (generation, [:]) }
        if let value = commonCache.values[key] { return value }
        let value = common.string(key)
        commonCache.values[key] = .some(value)
        return value
    }

    /// 覚えた値で読む数・真偽（性能第 4 步：窓口の更新のたびに読むバーの表示設定など）。直し方は Section.int・bool と同じ
    static func cachedCommonInt(_ key: String) -> Int? {
        cachedCommon(key).flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
    }

    static func cachedCommonInt(_ key: String, default fallback: Int) -> Int {
        cachedCommonInt(key) ?? fallback
    }

    static func cachedCommonBool(_ key: String, default fallback: Bool = false) -> Bool {
        cachedCommonInt(key).map { $0 != 0 } ?? fallback
    }
}
