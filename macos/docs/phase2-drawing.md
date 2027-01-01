# 阶段 2 第 28 步：绘制、颜色、选择

**结论**：编辑区按类型别设置的颜色绘制，默认颜色与原版相同（米色背景、蓝色行号、灰色的 TAB 记号、蓝色的换行记号、紫色的折り返し記号等）。深色模式按你选的方案处理：**编辑区照原版用设置里的颜色**，菜单、标题栏、滚动条跟随系统。光标会闪烁，输入法打开时变成红色（原版的「IMEキャレット」）。光标所在行下面有蓝色的下划线（原版的「カーソル行アンダーライン」）。可以用 Shift+方向键、拖动、Shift+点击选择，用 Option+拖动做矩形选择；选择范围的颜色按原版的规则混合。「設定」菜单里可以改字体。

## 与原版的对应

| 原版（Windows） | Mac 版 |
| --- | --- |
| 类型别设置「カラー」页的颜色（`ColorInfo`），默认值在 `CDocTypeSetting.cpp` | 同一份设置，核心库提供给视图（`Document::GetColor`） |
| 选择范围的颜色：文字色和背景色相同时按 30% 半透明叠上去（`GetTextColorByColorInfo2`） | 相同的计算 |
| 行号：「行番号」的颜色，修改过的行用「行番号（変更行）」（粗体） | 相同（`Document::IsLineModified`，撤销回到保存时的内容后恢复） |
| 行号区域右边的竖线：行号的文字色 | 相同 |
| [EOF]：浅蓝字、黑底 | 相同 |
| 光标：「キャレット」的颜色，输入法打开时「IMEキャレット」 | 相同；闪烁的速度按 macOS 的设置 |
| 「カーソル行アンダーライン」「カーソル行背景色」「奇数行の背景色」「カーソル位置縦線」 | 相同（后三个默认关闭，与原版一样） |
| Shift+移动、拖动选择、Shift+点击 | 相同 |
| 矩形选择：Alt+拖动 | **Option+拖动**（Mac 上 Option 相当于 Alt） |
| 有选择时输入：替换选择范围 | 相同 |
| すべて選択（Ctrl+A） | 「編集」>「すべて選択」（Cmd+A） |
| フォント設定（共通设置的字体） | 「設定」>「フォント設定…」打开 macOS 的字体面板，所有窗口一起重新排版 |
| 深色模式：编辑区按设置的颜色，窗口外框跟随系统 | 相同（你选的方案） |

默认字体：原版是「ＭＳ ゴシック」10 点，Mac 版最初用系统自带的等宽字体 Menlo 13 点（大小相近），2026-12-01 起默认用 App 同梱的更纱黑体 Mono SC 14 点（见下）。日文 Menlo 里没有，由系统换成其他字体显示，宽度按全角 2 桁排，所以对齐不乱。

汉字的字形（2026-11-29 修正）：原版的ＭＳ ゴシック里汉字正好是半角的 2 倍宽，汉字之间没有空隙。Menlo 13 点的半角是 8 点，汉字排 16 点，但系统换成的字体（苹方、ヒラギノ等）13 点的汉字只有 13 点宽，照原样画时每个汉字右边空出 3 点，「申哲」看起来像中间夹着空格。现在把换成的字体的字形放大到排版的宽度（最多 1.3 倍，剩下的左右平分），看起来和原版一样紧凑。排版、光标位置、列数都不变。

汉字・假名的大小（2026-12-01 再修正）：上面放大到填满全角一格的做法（约 1.23 倍），让汉字・假名比英文显得大。shin 决定用 Mac 的字体就好，不必和 Windows 一模一样：现在换成的字体（苹方、ヒラギノ等）照原来的大小（和编辑字体相同的字号）画，放在两格的正中，空隙左右平分（不像最早那样全在右边）。半角字、排版、行高都不变。

默认字体（2026-12-01 改）：照原来的大小画时汉字之间还是像夹着空格（Retina 截图量出字间空白 8～12 像素，修改前 3～6 像素）。根本的原因是 Menlo 这类英文等宽字体一个字约 0.6 个字号宽，汉字 1 个字号宽，汉字比 2 个英文字窄。所以默认字体换成「更纱黑体 Mono SC」（Sarasa Mono v1.0.44，`Sarasa-Mono-SC-Regular` 14 点）：英文・希腊・俄文字母、制表符正好 7 点，汉字・假名・全角记号正好 14 点，不用放大也没有空隙（13 点时英文 6.5 点，核心库的排版按整数点算成 7 点，汉字之间会多出 1 点，所以用 14 点）。选这个字体的理由（shin 2026-12-01 决定）：0 带点、1 l I 区分清楚，适合读写代码；同一个字体里有日本・大陆・台湾的汉字字形，不像 BIZ UDゴシック（日本写法）那样写简体中文时字形奇怪，也不让日本的用户看到大陆写法。

- 同梱：字体文件（原样，SIL Open Font License 1.1，SC・J・TC 的常规体・粗体共 6 个，约 85 MB）在 App 里（`macos/app/Resources/Fonts/`，`BundledFonts.swift`，Info.plist 的 `ATSApplicationFontsPath`），第一次启动、没有网络时也马上用（不请系统下载字体：shin 说先用代わりの字体、下载好再换“不完美”）。许可证原文在 `Fonts/LICENSE.txt` 和「ライセンス情報」。万一字体不在（App 被改动等）时依次用 Osaka−等幅（已经下载好时）、Menlo。字体有没有只看已经启用的字体（`EditorTextView.isFontInstalled`）：对还没下载的可下载字体用 `NSFont(name:)` 试，系统会弹出“要下载字体吗”的对话框挡住画面（CI 上界面测试因此失败过），界面测试确认启动时不出这个对话框。
- 连字：更纱黑体把 `==` `!=` `->` `=>` 等画成连字（OpenType 的 `calt`），字的位置就和核心库的排版对不上，所以关掉（`EditorTextView.withoutLigatures`：字体的特性 `calt` `liga` `dlig` `clig` 设为 0，画的属性也加 `kCTLigatureAttributeName` 0；核心库测宽度的 `MeasureWithCoreText` 也一样）。只设 `kCTLigatureAttributeName` 关不掉 `calt`（在 shin 的 Mac 上确认）。
- 汉字的写法：更纱黑体按地区分成不同的字体（SC＝大陆、J＝日本、TC＝台湾，字的宽度和收录的字完全相同）。同一个字体里的 `locl` 只换很少的字（骨 直 令 海 刃 都不变，2026-12-01 在 CI 上确认），所以画的时候按文字的地区换字体（`EditorTextView.regionalFont`，排版的宽度仍用 SC 测）。有假名（平假名・片假名・半角片假名，不算「・」「ー」）的部分用日本写法，其他跟系统的首选语言：繁体中文（zh-Hant、台湾・香港・澳门）用台湾写法，其他中文用大陆写法，其他（日文・韩文・英文等）用日本写法（`EditorTextView.textLanguage`）。字的宽度不变。
- 每个字排几格与原版的ＭＳ ゴシック相同（2026-12-01，shin 决定）：更纱黑体和ＭＳ ゴシック有的字宽度不同（框线、× ° ±、希腊・俄文字母、“” ‘’、∀ ∈ ≠ 等在更纱里是半角、ＭＳ ゴシック里是全角；↔ ▶ ☺ — 等相反），照更纱的宽度排的话 Windows 上用框线画的表会缩成一半。所以在 Windows 上用 GDI 实测ＭＳ ゴシック有的 BMP 的字全部（15759 字，CI 的 `charwidth-windows`，`macos/tools/charwidth/windows-charwidth.ps1`，结果 `macos/app/Tests/CharWidthSamples/expected/msgothic.txt`），做成表（`macos/tools/charwidth/make_table.py` → `macos/bridge/src/MSGothicFullWidth.inc`），测更纱黑体的宽度时照这个表的桁数（`EditorBridge.mm` 的 `MeasureWithCoreText`；用户选的别的字体照实际的宽度，与原版换字体时相同）。只看字本身，与文件的编码无关。画的时候字形比桁窄的用更纱的全角字形（OpenType 特性 `WWID`，框线能连起来），没有全角字形的窄字放在正中（开引号 “ ‘ 靠右、闭引号 ” ’ 靠左，`cellOffset`）。比桁宽的（↔ ▶ ☺ — 等）把普通的字形横向缩小到 1 格（不用半角字形 `NWID`：☺ 会变得像 θ，形状和原来不同。2026-12-02 shin 决定）。ＭＳ ゴシック没有的字（韩文、emoji、私用区的 Powerline 记号等）按字形的实际宽度。Mac 版的单元测试与同一个实测结果逐字比较（`DefaultFontTests.testCellWidthsSameAsMSGothic`）。代价：Mac・Linux 上按框线半角写的 UTF-8 目录树（`├──`）在默认字体下变宽（与 Windows 原版相同）。
- 「既定のフォントに戻す」：字体面板（設定 > フォント設定）下面的按钮，一下回到更纱黑体 14 点（原版没有。换了字体显示变差时用）。
- 这个字体自己的上下只有字号那么高，文字的高度至少取字号的 1.2 倍（上下平分），行和行不贴在一起。
- 以前的版本把当时的默认字体 Menlo 13 点保存成了用户的字体（shin 的 Mac 上确认），这样默认字体改了也换不过去，所以启动时只做一次：保存的是 Menlo 13 点时删掉，回到默认字体（特意选了 Menlo 13 点的人要再选一次）。
- 测试：`macos/app/Tests/DefaultFontTests.swift`（宽度正好一半、连字关掉、地区的字形、语言的判断、Menlo 13 点换回默认、画出来字间没有空隙・不放大・不超出行）、`BundledFontTests.swift`（同梱的文件・名字・登记）。


日文（2026-11-29 确认）：平假名、片假名、全角英数和记号都排两格并放大填满。半角片假名 Menlo 里没有，换成的字体只有 6.5 点宽（半角 8 点），以前只排 7 点，后面的字往左偏，上下的列对不齐。现在比半角窄（但有半角一半以上）的字也排成半角一格，与原版ＭＳ ゴシック相同（`CCharWidthCache::QueryPixelWidth` 的 Mac 分支）。宽度 0 的结合字符不变。

## 哪个字体里都没有的字（1.0.2，卡死测试）

很少见的汉字等，哪个字体里都没有的字，Core Text 要把全部字体找一遍（一种字 5～20 毫秒），最后用 LastResort 的方框。这种字有 1 千种的文件第一次显示要 15 秒，5 千种 74 秒，大纲也一样。

- 排版后发现用了 LastResort 的字就记下来（`EditorBridge.mm` 的 `MissingCharacters`），一种字只让 Core Text 找一次。
- 记下的种类多起来（4 种）时，在别的线程做一张「全部字体里有的字」的表（0.3 秒），平常的文件不做；字体增减时重做。字和字形的对照表（cmap）相同的字体只看一个（macOS 27 有 2,773 个，不同的只有 548 个；全部看要 0.6～1 秒）。
  做好以前不停下来等，还没记下的字照旧让 Core Text 找。1.0.2 最初的做法把重复的字也数进去，数到 16 个开始做表，再数 32 个就停下来等：只有几种这样的字的文件，启动后第一次显示也要多停 1 秒（2027-01-01 改）。
  能用的字体的名单（`CTFontManagerCopyAvailableFontURLs`）里没有 macOS 只当替代字体用的那些（`/System/Library/Fonts` 里约 160 个 Noto Sans：楔形文字、爪哇文字等），所以那个文件夹里不在名单上的也加进来。
- 记下的字（有了表以后是表里没有的字），一开始就指定 LastResort 字体，不让 Core Text 去找。正在用的字体自己有这个字时不指定。画出来的样子不变（测试与 Core Text 自己找的结果逐字比较）。大纲、印刷也一样。
  大纲等用系统字体的地方，直接指定的话和汉字、假名之间的空隙（1/8 字）和行高会变，所以字体不换，只把「替代字体的一览」换成 LastResort 一个（`EditorTextView.markingMissingCharacters`）。
- 私用区的字（U+E000～F8FF）不记，也不为它们做表：Core Text 不去找字体，马上就用 LastResort。用错文字编码打开的文件（比如把 UTF-8 的日文当成 UTF-16）里多半是这种字，以前也数进去，白做一张表，做表的 0.3 秒里画面也画得慢（2027-01-01 改）。为别的字做好了表的话，这种字也查表：二进制文件里有几千种，都让 Core Text 排一次的话打开要多花 1 秒。第 15、16 面的私用区和别的字一样慢，所以照旧。
- 排版时给文字加上「语言」的话，Core Text 每排一行都要重做一次替代字体的名单（只要行里有一个主字体没有的字，就多 2.5 毫秒）。确认一种字是不是哪里都没有时，只指定字体，不加语言（0.03 毫秒）。
- 有一处不同：这种字后面跟着结合文字（重音记号、ZWJ 等）时，macOS 27.3 的 Core Text 自己找的话会画成不相干的字（「ā」、国旗等），先指定时画的是原来的记号。

## 现在还没有的

- 语法颜色（注释、字符串、关键字等）：第 33 步已经做了（见[语法高亮](phase2-syntax-color.md)）。
- 复制、剪切、粘贴，矩形选择的编辑（每行插入、删除）：第 29 步已经做了（见[基本编辑](phase2-edit.md)）。
- 键盘的矩形选择（原版 Alt+Shift+方向键）、双击选择单词：第 34 步（菜单与快捷键）。
- ルーラー（编辑区上面的刻度尺，原版默认显示）：打算在第 34 步和「ルーラー表示」菜单一起做。
- 指定桁縦線、ノート線（原版默认不显示）：以后和类型别设置窗口一起做。
- 字体设置现在暂时存在 macOS 的偏好里，第 39 步做共通设置窗口时改成原版的设置文件。颜色的修改在第 40 步（类型别设置窗口）。

## 请你确认（可选）

在终端里逐条运行（第一次构建要几分钟）：

```sh
cd /Users/shenzhe/sakura-mac/sakura-mac
git checkout macos
git pull
git submodule update --init externals/Onigmo externals/bregonig externals/cmigemo
cd macos/app
xcodegen generate
open SakuraMac.xcodeproj
```

Xcode 打开后按 Cmd+R 运行，然后试：

1. 编辑区是米色的背景，行号是蓝色，光标所在行下面有一条蓝线。把 Mac 切到深色模式（系统设置 > 外观），编辑区不变，菜单和标题栏变深。
2. 输入几行文字，按住 Shift 按方向键，或者用鼠标拖动：选中的部分变成浅蓝色。这时输入文字，选中的部分被替换。
3. 按住 Option 拖动：出现矩形的选择范围。
4. Cmd+A 全部选择；按 Esc 取消。
5. 切换到日文输入法，光标变成红色。
6. 「設定」>「フォント設定…」，在字体面板里改大小，文字和行高跟着变。

## 测试

`macos/core/tests/test-mac-view.cpp`（核心库，3 个）：默认颜色与原版相同；编辑过的行、撤销后、打开和保存后的「変更行」。

`macos/app/Tests/MissingCharacterTests.swift`（App，1.0.2）：「哪个字体里都没有」的判断和 Core Text 一致，指定 LastResort 以后排出来的字形、位置和不指定时完全相同，快慢，大纲，印刷，装上有这个字的字体以后。

`macos/app/Tests/EditorDrawingTests.swift`（App）：默认颜色、浅色和深色模式下编辑区的颜色、选择范围颜色的混合、画出来的颜色（背景、行号、选择范围）、Shift+方向键、有选择时输入、すべて選択和 Esc、鼠标的拖动和 Shift+点击和 Option+拖动、改字体后重新排版、汉字・假名照 Mac 字体原来的大小（「国」的墨迹不超过字号、比英文大写高不到 1.35 倍）、在两格的正中、不超出行、假名不比汉字大、半角不放大。

以前的测试照旧通过。

## 文件

新建：

- `macos/core/tests/test-mac-view.cpp`：核心库的颜色测试
- `macos/app/Tests/EditorDrawingTests.swift`：App 的绘制、选择测试
- `macos/docs/phase2-drawing.md`：本文档

修改：

- `macos/core/include/sakura_core/SakuraCore.h`、`macos/core/api/SakuraCore.cpp`：颜色、変更行的接口
- `macos/core/tests/tests.cmake`、`macos/core/tests/core-api-link-check.cpp`：测试
- `macos/bridge/include/EditorBridge.h`、`macos/bridge/src/EditorBridge.mm`：桥接层
- `macos/app/Sources/EditorTextView.swift`：按颜色绘制、光标、选择、字体
- `macos/app/Sources/MainMenuBuilder.swift`：「すべて選択」「フォント設定…」
- `macos/app/Tests/TestCore.swift`：测试用默认字体
- `macos/README.md`：文档链接

原版 `sakura_core` 的文件这一步没有修改。
