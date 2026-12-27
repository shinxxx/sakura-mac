# Sakura Note

本目录存放 Sakura Editor 的 macOS 原生版本相关的代码和文档。目标是在功能上与 Windows 版保持一致，并上架 Mac App Store。

## 分支策略

- 本仓库 [shinxxx/sakura-mac](https://github.com/shinxxx/sakura-mac) 是独立仓库（不是 fork），2026-11-09 从 `shinxxx/sakura` 的 `macos` 分支连同完整历史迁移过来。
- `macos`：Mac 版的开发主分支，也是本仓库的默认分支。本仓库没有 `master` 分支。
- 上游 [sakura-editor/sakura](https://github.com/sakura-editor/sakura) 的更新通过额外的远程仓库 `upstream` 直接合并进 `macos`（见 [docs/upstream-sync.md](docs/upstream-sync.md)）。
- 跨平台改动（例如字符类型、CMake 构建）尽量写成可以回馈上游的形式，减少分叉。

## 目录结构

| 路径 | 内容 |
| --- | --- |
| `macos/docs/` | 各步骤的说明、功能对照表、与上游同步的流程 |
| `macos/tools/` | 辅助脚本（功能对照表生成、字符类型替换、编译检查、界面字符串生成、帮助数据生成（`help/`）、往返测试样本生成）和代码页表导出工具（`codepage_dump/`） |
| `macos/app/` | Xcode 工程定义（XcodeGen）和 Swift + AppKit 界面层 |
| `macos/core/` | Mac 版核心库（`sakura_core` 的跨平台部分）的 CMake 构建和 Mac 专用测试，测试数据在 `tests/data/`（阶段 1） |
| `macos/core/include/`、`macos/core/api/` | 核心库的对外接口（`sakura_core/SakuraCore.h`）和它的实现。界面层只通过这个头文件使用核心库（阶段 1 第 22 步） |
| `macos/thirdparty/` | 编译第三方源码（`externals/` 的 Onigmo、bregonig）用的 Mac 版配置和兼容头文件（阶段 1） |
| `macos/platform/` | 平台抽象层：Win32 类型和 API 的替代、字符类型、代码页转换表（`data/`）（阶段 1） |
| `macos/bridge/` | Objective-C++ 桥接层：把核心库接口包装成 Swift 能用的框架 `EditorBridge`（`include/EditorBridge.h`、`src/EditorBridge.mm`）（阶段 2 第 24 步） |
| `macos/app/Scripts/` | Xcode 构建时调用的脚本（`build-core.sh`：用 CMake 构建核心库的静态库） |
| `macos/app/Tests/` | 桥接层的单元测试（Swift、XCTest） |
| `macos/app/UITests/` | 自动界面测试（XCUITest）：真的启动 App 用键盘和菜单操作 |
| `macos/tools/run-tests.sh` | 一次跑完全部自动测试，只打印结果摘要（见 [docs/testing.md](docs/testing.md)） |
| `macos/tools/release/` | 签名、上传 TestFlight、公证（`release.sh`）和发布前的检查（`check-release.sh`）（见 [docs/phase2-release.md](docs/phase2-release.md)） |
| `macos/store/` | Mac App Store 的商店资料：三语的说明・关键词・截图的说明文字、隐私政策・支持页面、截图用的样本、审核备注（见 [docs/phase4-store.md](docs/phase4-store.md)、[docs/phase4-review-notes.md](docs/phase4-review-notes.md)）。检查和截图的合成在 `macos/tools/store/`，上传是 `macos/tools/release/store.sh` |

核心逻辑继续使用 `sakura_core/` 中的原版代码，不复制到本目录。

## 在 Mac 上构建

Mac 版只支持 Apple 芯片（arm64）的 Mac，不支持 Intel 芯片（2026-11-26 项目负责人决定）。App、桥接层框架、核心库都只编 arm64
（`Config/App.xcconfig` 的 `ARCHS = arm64`、`macos/core/CMakeLists.txt` 的 `CMAKE_OSX_ARCHITECTURES`），
CI 和 `run-tests.sh` 用 `macos/tools/check-arch.sh`（`lipo -archs`）确认只含 arm64。

需要 Xcode 15 或更新版本、[XcodeGen](https://github.com/yonaskolb/XcodeGen) 和 CMake，以及三个子模块（核心库的正则和 Migemo）。

```sh
brew install xcodegen cmake
git submodule update --init externals/Onigmo externals/bregonig externals/cmigemo
cd macos/app
xcodegen generate
open SakuraMac.xcodeproj
```

在 Xcode 里选好签名团队（Signing & Capabilities），按 Cmd+R 运行。
App 名称、Bundle ID、最低系统版本、架构都集中在 `macos/app/Config/App.xcconfig`。
构建时 Xcode 先运行 `macos/app/Scripts/build-core.sh`，用 CMake 把核心库构建到仓库根目录的 `build/xcode-core/<Debug|Release>/`，再链接进桥接层框架。按 Cmd+U 运行桥接层的单元测试。

一次跑完全部自动测试（核心库、App 单元测试、界面测试）：`macos/tools/run-tests.sh`（见 [自动测试](docs/testing.md)）。

核心库和单元测试可以不经 Xcode 单独构建：

```sh
cmake -S macos/core -B build/mac-core -DCMAKE_BUILD_TYPE=Debug
cmake --build build/mac-core -j 4
ctest --test-dir build/mac-core --output-on-failure
```

每次推送到 `macos` 分支，GitHub Actions 自动运行 `build-macos.yml`（Mac 版 App 的不签名构建和启动检查、核心库的单元测试、在 Windows 上导出代码页表）。从上游继承的 Windows 构建（MSVC、MinGW）、Cppcheck、Doxygen 在 `macos` 分支上不自动运行：2026-11-09 项目负责人决定 Mac 版只关注 Mac，不维护 Windows 版（需要时去掉各工作流里 `branches-ignore` 的两行即可恢复，也可以在 Actions 页面手动运行）。

## 许可证

原版代码遵循 zlib 许可证（见仓库根目录的 [LICENSE](../LICENSE)）。本 Mac 版是基于 Sakura Editor 的修改版，不是官方版本。

## 文档

- [功能对照表](docs/feature-matrix.md)
- [与上游同步的流程](docs/upstream-sync.md)
- [自动测试](docs/testing.md)
- [性能目标和测量](docs/performance.md)
- 阶段 1：[编译错误清单](docs/phase1-compile-errors.md) · [平台抽象层](docs/phase1-platform-layer.md) · [字符类型方案](docs/phase1-char-type.md) · [核心库构建](docs/phase1-core-build.md) · [编码模块](docs/phase1-charset.md) · [编码往返测试](docs/phase1-roundtrip.md) · [换掉 DLL](docs/phase1-extmodule.md) · [文档模型和语法类型](docs/phase1-doc-types.md) · [设置模块 env](docs/phase1-env.md) · [核心库接口](docs/phase1-core-api.md) · [阶段 1 验收](docs/phase1-review.md)
- 阶段 2：[桥接层](docs/phase2-bridge.md) · [输入法原型](docs/phase2-ime.md) · [窗口框架](docs/phase2-windows.md) · [排版](docs/phase2-layout.md) · [绘制和颜色](docs/phase2-drawing.md) · [基本编辑](docs/phase2-edit.md) · [打开与保存](docs/phase2-open-save.md) · [沙盒文件访问](docs/phase2-sandbox-files.md) · [查找与替换](docs/phase2-search.md) · [语法高亮](docs/phase2-syntax-color.md) · [菜单与快捷键](docs/phase2-menu-keys.md) · [导入原版设置](docs/phase2-import-settings.md) · [性能](docs/phase2-performance.md) · [签名与 TestFlight](docs/phase2-release.md)
- 阶段 3：[共通設定窗口](docs/phase3-common-settings.md) · [タイプ別設定窗口](docs/phase3-type-settings.md) · [キー割り当て・メニュー的设置](docs/phase3-command-settings.md) · [アウトライン解析](docs/phase3-outline.md) · [Grep・Grep置換](docs/phase3-grep.md) · [编辑辅助功能](docs/phase3-edit-support.md) · [マクロ](docs/phase3-macro.md) · [文件的安全功能](docs/phase3-file-safety.md) · [印刷](docs/phase3-print.md) · [界面本地化](docs/phase3-l10n.md) · [ヘルプ](docs/phase3-help.md)
- 阶段 5：[上架前必须的 3 项和宏用的小命令](docs/phase5-step55.md) · [单词・行单位的编辑](docs/phase5-step56.md) · [大小写・全半角・TAB 转换和插入](docs/phase5-step57.md) · [编码转换・解码保存・ビューモード・ファイルのプロパティ](docs/phase5-step58.md) · [复制的各种方式・剪贴板格式・文件操作](docs/phase5-step59.md) · [窗口分割・缩略图・窗口排列](docs/phase5-step60.md) · [标签分组・窗口一览](docs/phase5-step61.md) · [右键菜单・自定义菜单](docs/phase5-step62.md) · [输出窗口・功能键・历史管理・配置文件・命令行参数](docs/phase5-step63.md)
- 阶段 6：[改名「Sakura Note」和换图标](docs/phase6-rename.md)
- 1.0.1：[打开・保存的文件不带隔离标记](docs/phase6-quarantine.md)
- 1.0.2：[卡死测试找到的问题](docs/phase6-hang-fixes.md)
