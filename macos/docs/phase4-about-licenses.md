# 第 51 步：关于窗口和致谢页（许可证）

## 做了什么

- **バージョン情報**（第 34 步已做：原版的内容、zlib 许可证全文、「这是修改过的版本，不是官方版」的声明）加了按钮「ライセンス情報…」。
- 新的 **ライセンス情報** 窗口（`macos/app/Sources/LicenseWindow.swift`）：左边是 App 里包含的软件的一览，右边是选中的那一项的名字、版本、许可证、网址、说明和许可证原文（等宽字体）。
  App 菜单（「Sakura Note について」的下一项）也能打开。日文、英文、简体中文。
- 许可证原文放在 `macos/app/Resources/Licenses/`，原样放进 App 的 `Contents/Resources/Licenses/`。

| 一览 | 版本 | 许可证 | 原文（仓库里的原文件） |
| --- | --- | --- | --- |
| Sakura Editor | — | zlib License | `LICENSE` |
| Onigmo | 6.2.0 | BSD 2-Clause License（含 Oniguruma、Ruby BSDL 的部分） | `externals/Onigmo/COPYING` |
| bregonig | 4.20 | GPL 或 Artistic License，**选 Artistic License** | `externals/bregonig/perl_license.txt`、`bsd_license.txt` |
| C/Migemo（引擎） | 1.3e | MIT License | `externals/cmigemo/doc/LICENSE_MIT.txt` |

- bregonig 的源码没有修改（Mac 版用 `-include macos/thirdparty/bregonig/bregonig_mac.h` 编译），Artistic License 第 4 条要求写明原版的获取方法：说明里写了网址。
  1.0.2 起，做置換结果的函数换成自己写的 `macos/thirdparty/bregonig/subst_mac.cpp`（zlib License），bregonig 的文件还是原样（[phase1-extmodule.md](phase1-extmodule.md)）。**以后也不要给 bregonig 的源码打补丁**，不然「变更なし」的说明就不对了。
- Onigmo 从 1.0.2 起编译的是加了时限的拷贝（同上；子模块不动）。BSD License 允许修改，许可证原文照样附带；说明里没有写「没有修改」。
- Migemo 词典（SKK 词典，GPL）不附带（2026-11-09 的决定，见 phase1-extmodule.md），说明里写明。ctags、diffutils（GPL）也不附带。
- App 使用的 Apple 的框架（AppKit、WebKit、JavaScriptCore 等）是系统的一部分，不用列。

## 自动测试

- 单元测试 `LicenseTests`：
  - `Resources/Licenses/` 的文件与仓库里的原文件逐字节相同，测试的 bundle 里也有，没有多余的文件（更新子模块后许可证变了会失败）。
  - `project.yml` 的 `OTHER_LDFLAGS` 链接的库都有许可证；没有 Swift Package（加了也要加许可证）。
  - 版本与子模块的 `onigmo.h`、`version.h`、`VERSION` 相同。
  - 每一项的文字（名字、许可证、原文、说明）；英文、中文的说明。
  - バージョン情報的 zlib 许可证与仓库的 `LICENSE` 相同。
  - `project.yml` 和 bundle 里没有 Migemo 词典。
  - 窗口：一览 4 项、选中后右边是原文、等宽字体、OK 关闭；バージョン情報的按钮打开它；App 菜单里在「について」的下一项。
  - 外观：三种语言里按钮・标签的文字不被截断、互相不重叠、不超出窗口；截图写到 `$TMPDIR/sakura-dialog-shots/about-<语言>.png`、`licenses-<语言>.png`。
- 界面测试 `testLicenses`：ヘルプ > バージョン情報 →「ライセンス情報…」→ 点一览的每一项，右边的文字对；App 菜单也能打开；截图 `license-01-バージョン情報`、`license-02-ライセンス情報-C/Migemo`。
- `check-release.sh`（CI 的本机签名 Release、上传前）：App 里有 5 个许可证文件；不含 Migemo 词典、ctags、diffutils。
