// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import XCTest

/// 功能对照表的核对（计划第 50 步）。
///
/// macos/docs/feature-matrix.csv 的「Mac 版」列（macos/tools/feature_matrix_status.py 按源码填的）与
/// 运行时真的 CommandTable（菜单・快捷键）・MacroHost（宏）一致：
/// 「已移植」的命令一定能执行，「未移植」「不移植」的命令一定不能执行。
/// 移植了新的命令后忘了更新对照表，这个测试就失败（运行上面的脚本更新）。
final class FeatureMatrixTests: XCTestCase {
    private struct Row {
        let kind: String
        let name: String
        let code: Int?
        let category: String
        let status: String
    }

    private func rows() throws -> [Row] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/feature-matrix.csv")
        let text = try String(contentsOf: url, encoding: .utf8)
        var lines = text.split(whereSeparator: \.isNewline).map(String.init)
        let header = Self.fields(lines.removeFirst().trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF}")))
        func column(_ name: String) throws -> Int { try XCTUnwrap(header.firstIndex(of: name), "列「\(name)」") }
        let kind = try column("种类"), name = try column("命令名"), code = try column("编号")
        let category = try column("分类"), status = try column("Mac 版")
        return lines.map { line in
            let f = Self.fields(line)
            return Row(kind: f[kind], name: f[name], code: Int(f[code]), category: f[category], status: f[status])
        }
    }

    /// CSV 的一行（引号里的逗号不分开）
    private static func fields(_ line: String) -> [String] {
        var result: [String] = [], current = "", quoted = false
        var chars = Array(line)[...]
        while let c = chars.popFirst() {
            if c == "\"" {
                if quoted && chars.first == "\"" { current.append("\""); chars.removeFirst() } else { quoted.toggle() }
            } else if c == "," && !quoted {
                result.append(current); current = ""
            } else {
                current.append(c)
            }
        }
        result.append(current)
        return result
    }

    /// 菜单・快捷键或宏能执行这个功能
    private func executable(_ code: Int) -> Bool {
        CommandTable.selector(for: code) != nil
            || MacroHost.commandsHandledHere.contains(code)
            || MacroHost.functionsHandledHere.contains(code)
    }

    func testStatusMatchesCode() throws {
        let rows = try rows()
        XCTAssertEqual(rows.count, 469, "原版的全部命令 443 条 + 非命令功能 26 项")
        var counts: [String: Int] = [:]
        for row in rows {
            XCTAssertTrue(["已移植", "未移植", "不移植"].contains(row.status), "\(row.name)：\(row.status)")
            counts[row.status, default: 0] += 1
            guard row.kind == "命令", let code = row.code else { continue }
            if row.status == "已移植" {
                XCTAssertTrue(executable(code), "\(row.name)（\(code)）在对照表里是「已移植」，但 Mac 版执行不了")
            } else {
                XCTAssertFalse(executable(code), "\(row.name)（\(code)）已经能执行了：运行 macos/tools/feature_matrix_status.py 更新对照表")
            }
            if row.category == "沙盒下不可行" {
                XCTAssertNotEqual(row.status, "未移植", "\(row.name)：沙盒下不可行的写「不移植」")
            }
        }
        print("功能对照表：", counts)
    }
}
