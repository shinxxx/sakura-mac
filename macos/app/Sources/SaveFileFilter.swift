// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import Darwin

/// 保存パネルの一覧の絞り込み（全面重测 4 の差 ②。原版 CDocFileOperation::SaveFileDialog のファイルの種類）。
/// 原版の絞り込みは一覧に出すファイルだけで、入力する名前は縛らない。NSSavePanel の allowedContentTypes は名前の拡張子を変えたり
/// 確かめたりするので使わず、合わないファイルを選べなくする。フォルダはいつも選べる。
/// macOS 27 の保存パネルは今あるファイルをいつも灰色で並べる（allowedContentTypes を使っても隠さない）ので、見た目の違いは出ない
final class SaveFileFilter: NSObject, NSOpenSavePanelDelegate {
    /// ワイルドカード（*.cpp など）。nil は全部
    let patterns: [String]?

    init(patterns: [String]?) {
        self.patterns = patterns
    }

    /// 一覧に出してよいか（大文字小文字は区別しない。原版の Windows と同じ）
    func accepts(_ url: URL) -> Bool {
        guard let patterns else { return true }
        if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true { return true }
        let name = url.lastPathComponent
        return patterns.contains { fnmatch($0, name, FNM_CASEFOLD) == 0 }
    }

    func panel(_ sender: Any, shouldEnable url: URL) -> Bool {
        accepts(url)
    }
}
