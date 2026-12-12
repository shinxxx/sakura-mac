// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import CoreText

/// 性能第 6 步：启动时，主线程在等系统准备 App（NSApplication）的那段时间里，用另一个线程先把第一个窗口要用的东西读进来
/// （编辑用的字体、工具栏的图标）。只是提前读，得到的东西和主线程自己读的一样；没读完主线程也照常自己读
enum LaunchPrewarm {
    static func start() {
        let name = UserDefaults.standard.string(forKey: "EditorFontName") ?? "Sarasa-Mono-SC-Regular"
        let saved = UserDefaults.standard.integer(forKey: "EditorFontSize")
        let size = CGFloat(saved > 0 ? saved : 14)
        DispatchQueue.global(qos: .userInteractive).async {
            // 字体：建立、排一行、画到一个小位图上（字体文件和字形的准备是整个进程共用的）
            let font = CTFontCreateWithName(name as CFString, size, nil)
            let text = NSAttributedString(string: "0123456789 [EOF] ^", attributes: [.font: font])
            let line = CTLineCreateWithAttributedString(text)
            if let context = CGContext(data: nil, width: 64, height: 32, bitsPerComponent: 8, bytesPerRow: 0,
                                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                context.textPosition = CGPoint(x: 2, y: 8)
                CTLineDraw(line, context)
            }
        }
        DispatchQueue.global(qos: .userInteractive).async {
            _ = ToolbarIcons.shared	// 读图标的位图（建立是一次性的：主线程先用到时会等这里读完，不会读两遍）
        }
    }
}
