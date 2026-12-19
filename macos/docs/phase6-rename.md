# 阶段 6：改名「Sakura Note」和换图标（2026-12-17）

## 为什么改

准备上架 Mac App Store。App 审核指南 4.1(c) 规定：未经同意，不能在 App 的名字和图标里用别的开发者的产品名・图标。
旧的名字「Sakura Editor for Mac」含原版的产品名，旧的图标是原版图标（`icon_std.ico`）的放大。
shin 决定不依赖原版团队的同意，改成自己的名字和图标。原版的许可证（zlib）允许改造后再发布（包括收费），
条件是标明改造过、不冒充原版，这些在「バージョン情報」「ライセンス情報」和商店说明里已经写明。

## 改了什么

| 项目 | 之前 | 之后 |
|---|---|---|
| App 的名字（`APP_DISPLAY_NAME`） | Sakura Editor for Mac | Sakura Note（后台报重名时的备选：Sakura Port） |
| 图标 | 原版 32×32 图标的放大 | 自己画的 32×32 点阵图案（粉色底，折角的纸，没有花）的放大 |
| 版本号（`MARKETING_VERSION`） | 0.1.0 | 1.0.0 |
| 「バージョン情報」的第一行 | サクラエディタ for Mac Ver. … | Sakura Note Ver. … |
| 商店的版权栏 | 只写原作者 | 2026 shin. Based on Sakura Editor, 1998-2026 … |
| 日文关键词 | 以「サクラエディタ」开头 | 去掉（2.3.7 不允许把别人的产品名放进关键词） |
| 图标的底（2026-12-19，1.0.1） | 上浅下深的粉色渐变 | 一种樱花粉 #FFB7C5 |
| 说「本 App 要重新启动」的两个确认框（すべて初期設定に戻す、Windows 版の設定をインポート。2026-12-19，1.0.1） | サクラエディタを再起動します 等 | Sakura Note を再起動します 等（日・英・中） |
| 功能名 F_EXITALL（ファイル菜单、按键设定等显示功能名的地方）和 共通設定 > 全般 的勾选框（2026-12-19，1.0.1） | サクラエディタの全終了 | Sakura Note の全終了（英：Exit Sakura Note completely，中：完全退出 Sakura Note）。和 Windows 原版的对照里这一项是有意不同。帮助的内容是原版的，不改 |

## 没改的

- Bundle ID（`com.hanagumo.texteditor`）：设定按 Bundle ID 保存，不改就不丢用户的设定。
- 原版的帮助（标题「サクラエディタ ヘルプ」和内容）、原作者的版权表示、许可证全文：这些是原版的著作，照原样保留。
- 商店说明里「基于 Sakura Editor」的事实说明。

## 自动检查

- `macos/tools/store/check_store.py` 的 `check_app_name`：App 的名字含原版的产品名就报问题。
- `macos/tools/store/test_check_store.py` 的 `AppNameTests`：名字是 Sakura Note；图标脚本不读原版的图标；
  旧的名字只留在历史记录和安装脚本（删旧版）里。
- `macos/tools/icon/make_app_icon.py --check`：仓库里的图标与脚本的生成结果相同（CI）。

## 安装

`macos/tools/install-app.sh` 装「Sakura Note.app」时，把 /Applications 里旧的「Sakura Editor for Mac.app」移到废纸篓。
