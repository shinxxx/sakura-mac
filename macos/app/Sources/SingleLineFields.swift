// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit

/// 第 8 次全面测试（B5）：1 行の入力欄。原版（Windows のエディットコントロール）と同じく、改行のある文字を貼り付けたら最初の改行の前だけを入れる。
/// Mac の入力欄は改行をそのまま受け取り、見えないまま検索・置換の文字に混ざっていた。
/// 貼り付け・ドロップ・サービスなど、文字が入る前にはどれもフィールドエディターが delegate（欄そのもの）の下のメソッドに聞く
enum SingleLine {
    static func shouldChange(_ editor: NSTextView, _ range: NSRange, _ text: String?) -> Bool {
        guard let text, let end = text.firstIndex(where: \.isNewline) else { return true }
        editor.insertText(String(text[..<end]), replacementRange: range)
        return false
    }
}

final class SingleLineTextField: NSTextField {
    @objc(textView:shouldChangeTextInRange:replacementString:)
    func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString text: String?) -> Bool {
        SingleLine.shouldChange(textView, range, text)
    }
}

final class SingleLineComboBox: NSComboBox {
    @objc(textView:shouldChangeTextInRange:replacementString:)
    func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString text: String?) -> Bool {
        SingleLine.shouldChange(textView, range, text)
    }
}

final class SingleLineSearchField: NSSearchField {
    @objc(textView:shouldChangeTextInRange:replacementString:)
    func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString text: String?) -> Bool {
        SingleLine.shouldChange(textView, range, text)
    }
}
