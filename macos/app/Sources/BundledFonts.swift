// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import CoreText

/// App に同梱するフォント（2026-12-01）。
///
/// 默认字体「更纱黑体 Mono」（Sarasa Mono，常规体・粗体）放在 App 里（Contents/Resources/Fonts/），
/// SC（大陆的字形，默认）・J（日本）・TC（台湾）の 3 つ（字的宽度全部相同。按文字的地区换：EditorTextView.regionalFont）。
/// 不用等系统下载：第一次启动、没有网络时也马上用这个字体。
/// 字体是 Sarasa Gothic v1.0.44 的原样文件（SIL Open Font License 1.1，https://github.com/be5invis/Sarasa-Gothic），
/// 许可证的原文在同一个文件夹（LICENSE.txt）和「ライセンス情報」里。
/// Info.plist 的 ATSApplicationFontsPath 让系统在 App 启动时登记；单元测试（不启动 App）和万一没登记上时
/// 用 `register()` 登记到这个进程
enum BundledFonts {
    /// フォントのライセンス（Resources/Fonts/。字体和许可证一起分发）
    static let licenseFile = "LICENSE.txt"
    /// 同梱するフォントのファイル（Resources/Fonts/）
    static let files = ["SarasaMonoSC-Regular.ttf", "SarasaMonoSC-Bold.ttf",
                        "SarasaMonoJ-Regular.ttf", "SarasaMonoJ-Bold.ttf",
                        "SarasaMonoTC-Regular.ttf", "SarasaMonoTC-Bold.ttf"]
    /// 各ファイルの PostScript 名
    static let postScriptNames = ["Sarasa-Mono-SC-Regular", "Sarasa-Mono-SC-Bold",
                                  "Sarasa-Mono-J-Regular", "Sarasa-Mono-J-Bold",
                                  "Sarasa-Mono-TC-Regular", "Sarasa-Mono-TC-Bold"]

    /// 字体文件的位置（找不到时 nil）
    static func url(_ file: String, bundle: Bundle = L10n.bundle) -> URL? {
        guard let url = bundle.resourceURL?.appendingPathComponent("Fonts/\(file)"),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    /// 还没启用的同梱字体登记到这个进程。返回新登记的个数
    @discardableResult
    static func register(bundle: Bundle = L10n.bundle) -> Int {
        var count = 0
        for (file, name) in zip(files, postScriptNames) where !EditorTextView.isFontInstalled(name) {
            guard let url = url(file, bundle: bundle) else { continue }
            var error: Unmanaged<CFError>?
            if CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) {
                count += 1
            } else {
                error?.release()
            }
        }
        if count > 0 { EditorTextView.installedFontNamesCache = nil }	// 性能第 4 步：记下的字体名字作废
        return count
    }
}
