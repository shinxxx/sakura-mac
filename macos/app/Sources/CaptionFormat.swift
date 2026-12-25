// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import EditorBridge

/// 第 8 次全面测试（C8）：タイトルバー・タブの文字の書式（共通設定『ウィンドウ』のタイトルバー、『タブバー』のタイトル書式）。
/// 既定の書式のままなら Mac 版の表示（ファイル名と、サブタイトルに文字コード）、変えてあれば原版と同じく書式から作る
enum CaptionFormat: CaseIterable {
    case active, inactive, tab

    var key: String {
        switch self {
        case .active: return "szWinCaptionActive"
        case .inactive: return "szWinCaptionInactive"
        case .tab: return "szTabWndCaption"
        }
    }

    /// 原版の既定（CShareData::InitShareData）
    private var original: String {
        let window = "${U?(更新)$} - $A $V ${R?(ビューモード)$:(上書き禁止)$}${M?  【キーマクロの記録中】$} $<profile>"
        switch self {
        case .active: return "${w?$h$:アウトプット$:${I?$f$n$:$N$n$}$}" + window
        case .inactive: return "${w?$h$:アウトプット$:$f$n$}" + window
        case .tab: return "${w?【Grep】$h$:【アウトプット】$:$f$n$}${U?(更新)$}${R?(ビューモード)$:(上書き禁止)$}${M?【キーマクロの記録中】$}"
        }
    }

    /// 既定の書式の中の、言語で変わる言葉（日本語・英語・中国語。原版 CShareData::ConvertLangValues が、言語を替えたときに置き換える）
    private static let words = [
        ["【Grep】", "[Grep]", "[Grep]"],						// STR_TAB_CAPTION_OUTPUT
        ["【アウトプット】", "[Output]", "[输出]"],				// STR_TAB_CAPTION_GREP
        ["アウトプット", "Output", "输出窗口"],					// STR_CAPTION_ACTIVE_OUTPUT
        ["(更新)", "(Update)", "(已修改)"],						// STR_CAPTION_ACTIVE_UPDATE
        ["(ビューモード)", "(View mode)", "(查看模式)"],			// STR_CAPTION_ACTIVE_VIEW
        ["(上書き禁止)", "(Read only)", "(只读)"],				// STR_CAPTION_ACTIVE_OVERWRITE
        ["【キーマクロの記録中】", "[REC Key macro]", "[录制 按键宏]"],	// STR_CAPTION_ACTIVE_KEYMACRO
    ]

    private static let defaults: [CaptionFormat: Set<String>] = Dictionary(uniqueKeysWithValues: allCases.map { format in
        (format, Set((0..<3).map { language in
            words.reduce(format.original) { $0.replacingOccurrences(of: $1[0], with: $1[language]) }
        }))
    })

    /// 設定した書式。既定のままなら nil
    var custom: String? {
        guard let format = Ini.cachedCommon(key), !(Self.defaults[self]?.contains(format) ?? false) else { return nil }
        return format
    }
}
