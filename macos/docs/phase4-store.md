# 第 53 步：商店资料

Mac App Store 的商店页面用的资料（说明、关键词、截图、分类、价格等）放在仓库里，用 App Store Connect API 放上去。
资料的检查、截图的生成和检查、上传后的确认都是自动的；只有 App 隐私标签（没有 API）要在网页上点一次。

## 定下来的内容（2026-11-29）

| 项目 | 内容 | 说明 |
| --- | --- | --- |
| 名字 | Sakura Note | `macos/app/Config/App.xcconfig` 的 `APP_DISPLAY_NAME`（名字只放在一处，三个语言相同）。2026-12-17 从「Sakura Editor for Mac」改名（见 [phase6-rename.md](phase6-rename.md)） |
| 语言 | 日文（主要）、英文（en-US）、简体中文（zh-Hans） | 与 App 的界面相同（第 48 步） |
| 主分类 / 副分类 | 开发者工具（DEVELOPER_TOOLS）/ 效率（PRODUCTIVITY） | 主分类与 Info.plist 的 `LSApplicationCategoryType`（developer-tools）相同 |
| 价格 | 免费 | 原版是免费的开源软件 |
| 销售范围 | 所有国家和地区，新的国家和地区也自动加上 | |
| 年龄分级 | 全部「无」→ 4+ | 文本编辑器，没有暴力、赌博、网页浏览、用户之间的交流等内容 |
| 内容版权 | 不使用第三方的内容 | 打开的文件是用户自己的 |
| 版权 | 2026 shin. Based on Sakura Editor, 1998-2026 Norio Nakatani & Collaborators, Sakura Editor Organization | Mac 版的作者 + 原版的作者（2026-12-17 改：只写原作者的话看起来像原版团队自己发布） |
| 版本号 | App.xcconfig 的 `MARKETING_VERSION`（2026-12-17 起 1.0.0，2026-12-18 起 1.0.1，2026-12-22 起 1.0.2） | App Store Connect 的准备提交的版本号对齐这个 |
| 隐私政策网址 | https://github.com/shinxxx/sakura-mac/blob/macos/macos/store/privacy-policy.md | 本仓库是公开的，GitHub 的文件页面就能用，不用另外的网站 |
| 支持网址 | https://github.com/shinxxx/sakura-mac/blob/macos/macos/store/support.md | 问题反馈用 GitHub Issues |
| 营销网址 | https://github.com/shinxxx/sakura-mac | |

说明里写明「サクラエディタを macOS 用に移植・改変したもので、公式版ではありません」和 zlib License：
zlib 许可证要求改变过的版本写明，不能冒充原版（第 2 条）。价格的词（免费等）不写在名字・副标题・关键词・截图里（审核指南 2.3.7），
别的平台的名字不写（2.3.10）。

## 文件

| 文件 | 内容 |
| --- | --- |
| `macos/store/store.json` | 各语言共用的部分（上表） |
| `macos/store/<语言>/subtitle.txt` | 副标题（30 字以内） |
| `macos/store/<语言>/keywords.txt` | 关键词（逗号分隔，100 字以内） |
| `macos/store/<语言>/promotional_text.txt` | 宣传文本（170 字以内，以后不用审核就能改） |
| `macos/store/<语言>/description.txt` | 说明（4000 字以内） |
| `macos/store/<语言>/screenshots.txt` | 截图上的说明文字（一行一张，与截图的场面同样的顺序） |
| `macos/store/privacy-policy.md`、`support.md` | 隐私政策、支持页面（日・英・中） |
| `macos/store/screenshots/sample-<语言>.cpp` | 截图里打开的样本（自己写的，注释是这个语言） |
| `macos/tools/store/check_store.py` | 资料的检查 |
| `macos/tools/store/compose_screenshots.swift` | 截图的合成和检查 |
| `macos/tools/release/store_upload.py`、`store.sh` | 放到 App Store Connect、确认 |
| `macos/tools/release/test_store_upload.py` | 上传工具的测试（假的 API） |

## 截图

App Store 的 Mac 的截图要 16:10 的 1280×800、1440×900、2560×1600、2880×1800 之一。这里做 2880×1800，每个语言 4 张：

1. 编辑画面（C++ 的样本，强调表示、行号、ルーラー、ステータスバー）
2. アウトライン解析（左ドッキング）
3. 検索ダイアログ（正規表現 `count\w*` を入れたところ）
4. タイプ別設定 > カラー

做法：

1. 界面测试 `testStoreScreenshots`：App 用 `-SakuraUITestingStoreScene <场面>` 和 `-SakuraUITestingOpenPath <样本>` 启动
   （`UITesting.swift`：窗口调成 1120×700 点、打开场面的窗口），浅色外观（App 里设 `NSApp.appearance`），
   截编辑窗口的范围（上面的对话框也在里面），名字是 `store-<语言>-<序号>-<场面>`。同时确认窗口的内容（関数の一覧、正規表現的勾、カラーのページ等）。
2. `run-tests.sh` 取出截图后用 `compose_screenshots` 合成：浅色的背景、上面一行说明文字（日文用ヒラギノ、中文用苹方，
   避免汉字用错字形）、下面放截图（窗口的圆角外面剪掉、加阴影）。结果在 `macos/app/build/test-results/<时间>/store-screenshots/<语言>/`。
3. 合成时自动检查：每个语言 4 张都有、2880×1800、没有透明通道、截图不是空白、说明文字一行放得下（字号不小于 56 点）、
   窗口的圆角外面没有桌面的颜色。
   有问题时 `run-tests.sh` 算失败。CI 也合成一遍，结果放在 Actions 的 `store-screenshots`（CI 的画面小、是 1 倍的，只用来确认能合成；窗口角的检查在 CI 上只打印提醒）。
4. 合成的图由 Claude 逐张查看（截断、重叠、文字、字形），确认后上传。

## 放到 App Store Connect

```sh
macos/tools/release/store.sh dry-run   # 打印要改的地方，不改
macos/tools/release/store.sh upload    # 改成仓库里的资料、上传最近一次合成的截图，之后自动再比较一遍
macos/tools/release/store.sh status    # 只读：和仓库比较（相同时返回 0）
```

用 `~/.config/sakura-mac/signing.env` 的 API 密钥（第 37 步），不用 Apple ID 的密码。年龄分级的 PATCH 一定带 `socialMedia`
（GET 不返回却是必需的，2026-11-29 的 HTTP 409）；Apple 以后再加知道的项目时按错误信息补上「无」再发一次。提交审核之前可以随时再改、再上传；
截图只在和仓库的图不同时全部换掉。价格已经设成免费以外时、销售范围已经设置过时不自动改（只报告）。

## 只能在网页上做的

- **App 隐私标签**：App Store Connect →「App」→ Sakura Note →「App 隐私」→「开始」→
  「否，我们不从此 App 中收集数据」→ 存储 →「发布」（第 52 步，没有 API）。隐私政策网址由 `store.sh upload` 填好。
- 审核信息的联系人（姓名、电话、邮件）：个人信息，不放进仓库（第 54 步的备注由工具填）。

## 上传的结果（2026-11-29）

`store.sh upload` 放好了全部资料（3 个语言的名字・副标题・说明・关键词・宣传文本・网址、分类、年龄分级、免费、所有国家和地区、
版本 0.1.0 和版权、每个语言 4 张截图），之后的 `status` 是「与仓库相同」。截图是 Mac 上的 run-tests.sh
（test-results/20261129-232624）做的，Claude 逐张看过。

看截图时发现并修好的：英文的查找对话框「Find what」被截断（标签放不下时加宽，三个语言的布局测试）、
ジャンプ对话框的「テキストの」也被截断（测试发现）、中文的大纲里同一个名前空間・クラス按函数分成了好几项
（原版中文语言包的追加文字列没有空格；`rc_supplement.json` 补上，核心库和界面测试确认）、
ドッキングしたアウトラインの選択行が黒地に黒（`OutlineRowView.isEmphasized`）。

## 自动测试

- `check_store.py`（CI、run-tests.sh）：每个语言的文件都有、字数限制、关键词的格式・重复・与名字重复、价格的词、别的平台的名字、
  「不是官方版」和 zlib、分类与 Info.plist 一致、网址指向仓库里存在的文件、隐私政策与隐私清单一致（不收集数据）、
  截图的说明的行数与场面的个数一致、样本文件都有。
- `test_store_upload.py`（CI、run-tests.sh）：空的 App 记录 → 全部新建（名字用 App.xcconfig 的、年龄分级只发返回的项目、免费的价格点、
  所有国家和地区、截图分段上传）；已经相同 → 什么也不改；文字改了 → 只改那一项；价格不是免费 → 只报告；dry-run・status 不写；
  不发送联系人等个人信息。
- 界面测试 `testStoreScreenshots` 和合成时的检查（上面）。
- 上传后 `store.sh` 自动用 `status` 再比较一遍（App Store Connect 上的资料与仓库相同）。
