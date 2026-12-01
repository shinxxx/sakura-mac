// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import CoreText
import EditorBridge

/// 默认字体「BIZ UDゴシック」的下载（2026-12-01）。
///
/// BIZ UDゴシック 是 Apple 提供的“可下载字体”：macOS 里有它的登记，但字形文件要用的时候才从 Apple 下载
/// （字体册里显示为灰色）。启动时还没下载的话，在后台请系统下载（下载由系统做，App 不需要网络的权限）。
/// 下载好时，用户没有自己选过字体的话，所有窗口换成这个字体。下载不了（没有网络等）时继续用代わりの字体
enum DefaultFontDownloader {
    /// 下载好、换了字体时发出（测试用）
    static let didFinishNotification = Notification.Name("SakuraDefaultFontDidDownload")

    /// 启动时排版用了代わりの字体吗（AppDelegate 记下）
    static var layoutUsesFallback = false

    /// 默认字体现在能用吗
    static var isDefaultFontAvailable: Bool {
        NSFont(name: EditorTextView.defaultFontName, size: CGFloat(EditorTextView.defaultFontSize)) != nil
    }

    /// 需要时开始下载。已经有了时不下载，返回 false。
    /// 已经有了时也换一次字体：App 刚启动时（applicationWillFinishLaunching）可下载字体有时还取不到，
    /// 窗口先用了代わりの字体（2026-12-01 在 shin 的 Mac 上确认）
    @discardableResult
    static func startIfNeeded(completion: ((Bool) -> Void)? = nil) -> Bool {
        if isDefaultFontAvailable {
            if layoutUsesFallback, !EditorTextView.hasUserFont {
                layoutUsesFallback = false
                EditorTextView.applyDefaultFont()
            }
            return false
        }
        download(name: EditorTextView.defaultFontName) { ok in
            DispatchQueue.main.async {
                if ok, isDefaultFontAvailable, !EditorTextView.hasUserFont {
                    EditorTextView.applyDefaultFont()
                    NotificationCenter.default.post(name: didFinishNotification, object: nil)
                }
                completion?(ok)
            }
        }
        return true
    }

    /// 请系统下载字体（CTFontDescriptorMatchFontDescriptorsWithProgressHandler）。
    /// 完成时用 true 叫 completion，失败时 false（在后台的线程上）
    static func download(name: String, completion: @escaping (Bool) -> Void) {
        let descriptor = CTFontDescriptorCreateWithAttributes([kCTFontNameAttribute: name] as CFDictionary)
        var finished = false
        let started = CTFontDescriptorMatchFontDescriptorsWithProgressHandler([descriptor] as CFArray, nil) { state, _ in
            switch state {
            case .didFinish:
                if !finished {
                    finished = true
                    completion(true)
                }
            case .didFailWithError:
                if !finished {
                    finished = true
                    completion(false)
                }
            default:
                break
            }
            return true
        }
        if !started {
            completion(false)
        }
    }
}
