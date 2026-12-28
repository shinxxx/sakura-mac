// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit

// 不使用 Storyboard / Nib，菜单和窗口都在代码中构建，
// 以便日后按原版的 MainMenu.ini 动态生成菜单。
// 按住字母键时连续输入（与原版相同）。macOS 默认按住字母键会弹出重音字符的选择窗口，不连续输入，
// 这里只对本 App 关掉。重音字符仍可以用 Option 键输入
LaunchTrace.mark("main")
EditorTextView.registerInputDefaults()
// 第 63 步：コマンドライン引数のファイルは自分で開く（AppKit は -X=1 等もファイル名とみなすので開かせない）
LaunchOptions.registerDefaults()
// 性能第 6 步：等系统准备 App 的时间里，另一个线程先读字体和工具栏的图标
LaunchPrewarm.start()
let app = SakuraApplication.shared
// 打开对话框加编码选择（第 30 步）：最先建立的实例成为 NSDocumentController.shared
_ = SakuraDocumentController()
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
LaunchTrace.mark("run")
app.run()
