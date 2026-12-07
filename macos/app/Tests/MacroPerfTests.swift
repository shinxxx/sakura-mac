// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 81 步：マクロの実行速度（原版は第 79 步の対照マクロ 2 本を CI で約 18 秒、Mac 版は 1 本 13〜23 分かかっていた）。
///
/// 第 79 步の対照マクロと同じ種類の命令・関数（文書を作り直す、キャレット移動、入力、取り消し、クリップボード、ExpandParameter 等）を
/// 決まった回数だけ JScript マクロで呼び、1 回あたりの時間を「[PERF] macro 名前: N us/call」で出す。
/// 上限は Debug 構建・CI の機械で、原版（Windows の CI で 1 回あたり数十 μs）の数倍の余裕を見て決める。
final class MacroPerfTests: XCTestCase {
    private var document: SakuraDocument?

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        OutlineWindowController.hidesOnDeactivate = false
    }

    override func tearDown() {
        document?.close()
        document = nil
    }

    /// 編集画面を開く（第 64 步の対照と同じく本物の窓口）
    private func openView() throws -> EditorTextView {
        let document = SakuraDocument()
        NSDocumentController.shared.addDocument(document)
        document.makeWindowControllers()
        document.showWindows()
        self.document = document
        let view = try XCTUnwrap(document.editorWindowController?.textView)
        view.window?.makeFirstResponder(view)
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        return view
    }

    /// ベンチマークのマクロ。各行「名前<TAB>呼び出しの数<TAB>ミリ秒」を文書に書く
    static let benchmark = #"""
var R = [];
var BASE = "ab\tcdあいef\r\n12345678\r\n漢字かな\r\n\r\nx\r\nlast";
function bench(name, calls, f) {
	var t = new Date().getTime();
	f();
	R.push(name + "\t" + calls + "\t" + (new Date().getTime() - t));
}
function setText(text) {
	Editor.CancelMode();
	if (!Editor.IsInsMode()) Editor.ChgmodINS();
	Editor.SelectAll();
	Editor.Delete();
	if (text != "") Editor.InsText(text);
	Editor.GoFileTop();
	Editor.CancelMode();
}
Editor.ChangeType(2);
Editor.SetDrawSwitch(0);
setText(BASE);
var N = %N%;
bench("ExpandParameter", N, function () { for (var i = 0; i < N; i++) Editor.ExpandParameter("$y"); });
bench("GetLineStr", N, function () { for (var i = 0; i < N; i++) Editor.GetLineStr(1); });
bench("IsTextSelected", N, function () { for (var i = 0; i < N; i++) Editor.IsTextSelected(); });
bench("MoveCursor", N, function () { for (var i = 0; i < N; i++) Editor.MoveCursor(2, 1 + i % 8, 0); });
bench("UpDown", N, function () { for (var i = 0; i < N; i += 2) { Editor.Down(); Editor.Up(); } });
bench("CharUndo", N, function () { for (var i = 0; i < N; i += 2) { Editor.Char(0x5A); Editor.Undo(); } });
bench("InsTextUndo", N, function () { for (var i = 0; i < N; i += 2) { Editor.InsText("I1\r\nI2"); Editor.Undo(); } });
bench("Clipboard", N, function () { for (var i = 0; i < N; i += 2) { Editor.SetClipboard(0, "C"); Editor.GetClipboard(0); } });
bench("SetText", N, function () { for (var i = 0; i < N; i += 7) setText(BASE); });
bench("Mixed79", N, function () {
	for (var i = 0; i < N; i += 25) {	// 1 回に 25 呼び出し
		setText(BASE);
		Editor.MoveCursor(2, 3, 0);
		Editor.SetClipboard(0, "(empty)");
		Editor.Paste();
		Editor.ExpandParameter("$y"); Editor.ExpandParameter("$x"); Editor.IsTextSelected();
		Editor.CancelMode(); Editor.InsText("|"); Editor.GetLineStr(2); Editor.Undo();
		Editor.Undo(); Editor.GetLineCount(0);
		for (var k = 1; k <= 6; k++) Editor.GetLineStr(k);
	}
});
setText("");
Editor.SetDrawSwitch(1);
Editor.InsText(R.join("\r\n"));
"""#

    /// 1 回あたりの時間（マイクロ秒）を名前ごとに
    private func runBenchmark(_ view: EditorTextView, calls: Int) throws -> [String: Double] {
        var errors: [String] = []
        let saved = MacroHost.showError
        defer { MacroHost.showError = saved }
        MacroHost.showError = { _, message in errors.append(message) }
        let code = Self.benchmark.replacingOccurrences(of: "%N%", with: String(calls))
        view.execExternalMacro(path: code, type: "js")
        XCTAssertEqual(errors, [])
        return Self.parse(view.document.text)
    }

    private static func parse(_ text: String) -> [String: Double] {
        var result: [String: Double] = [:]
        for line in text.components(separatedBy: "\r\n") {
            let parts = line.components(separatedBy: "\t")
            guard parts.count == 3, let n = Double(parts[1]), let ms = Double(parts[2]), n > 0 else { continue }
            result[parts[0]] = ms * 1000 / n
        }
        return result
    }

    static let names = ["ExpandParameter", "GetLineStr", "IsTextSelected", "MoveCursor", "UpDown", "CharUndo", "InsTextUndo",
                        "Clipboard", "SetText", "Mixed79"]
    /// 1 回あたりの上限（マイクロ秒）。CI では実測の 3〜10 倍。クリップボードはシステムの NSPasteboard（XPC）で揺れが大きい（CI で 300〜520）
    static let limits: [String: Double] = [
        "ExpandParameter": 300, "GetLineStr": 300, "IsTextSelected": 300, "MoveCursor": 600, "UpDown": 600, "CharUndo": 800,
        "InsTextUndo": 800, "Clipboard": 2000, "SetText": 600, "Mixed79": 600,
    ]

    private func check(_ result: [String: Double], _ label: String) {
        XCTAssertEqual(Set(result.keys), Set(Self.names))
        for name in Self.names {
            let us = result[name] ?? .infinity
            let limit = Self.limits[name] ?? 0
            print(String(format: "[PERF] macro%@ %@: %.1f us/call (limit %.0f)", label, name, us, limit))
            XCTAssertLessThan(us, limit, "\(name)\(label) が遅い")
        }
    }

    /// JScript マクロの命令・関数 1 回の時間
    func testJScriptMacroCallSpeed() throws {
        let view = try openView()
        _ = try runBenchmark(view, calls: 200)	// 準備運転（JavaScriptCore・フォント等）
        check(try runBenchmark(view, calls: 2000), "")
    }

    /// スクリプトのスレッドはメインスレッドと同じ QoS（違うとお互いを待つたびに優先度の逆転になり、
    /// Debug の Thread Performance Checker が毎回警告と backtrace を出して CI のマクロが何十倍も遅くなった）
    func testScriptThreadHasMainThreadQoS() throws {
        let view = try openView()
        JSMacroRunner.lastScriptQualityOfService = nil
        view.execExternalMacro(path: "Editor.GetLineStr(1);", type: "js")
        XCTAssertEqual(JSMacroRunner.lastScriptQualityOfService, JSMacroRunner.currentQualityOfService())
    }

    /// 「マクロ実行中・・・」の窓口（キャンセル確認待ち時間を過ぎた）が出ている間も遅くならない
    /// （第 81 步まで：窓口が出た後は命令・関数 1 回に 50〜90 ms かかっていた）
    func testJScriptMacroCallSpeedWithCancelPanel() throws {
        let view = try openView()
        let saved = EditorCore.commonSetting(section: "Macro", key: "nMacroCancelTimer") ?? "10"
        defer {
            _ = EditorCore.setCommonSetting(saved, section: "Macro", key: "nMacroCancelTimer")
            JSMacroRunner.cancelPanelDidShow = nil
        }
        XCTAssertTrue(EditorCore.setCommonSetting("1", section: "Macro", key: "nMacroCancelTimer"))
        var shown = false
        JSMacroRunner.cancelPanelDidShow = { _ in shown = true }
        // 1.5 秒は命令を呼び続けて窓口を出してから測る
        let code = Self.benchmark.replacingOccurrences(of: "var N = %N%;",
            with: "var T0 = new Date().getTime(); while (new Date().getTime() - T0 < 1500) Editor.GetLineStr(1);\nvar N = %N%;")
        var errors: [String] = []
        let savedError = MacroHost.showError
        defer { MacroHost.showError = savedError }
        MacroHost.showError = { _, message in errors.append(message) }
        view.execExternalMacro(path: code.replacingOccurrences(of: "%N%", with: "1000"), type: "js")
        XCTAssertEqual(errors, [])
        XCTAssertTrue(shown, "「マクロ実行中・・・」の窓口が出なかった")
        check(Self.parse(view.document.text), " (cancel panel)")
    }
}
