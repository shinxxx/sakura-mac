# 画面上什么都不出的小检查程序（第 8 次全面重测时做的）

全面重测（`../run-full-retest.sh`）是界面测试，要占用鼠标和键盘，跑一遍将近一天。这里的小程序直接调用 App 和核心库的部件，画面上什么都不出，**界面测试正在跑的时候也能用**（同时只跑一个，优先度已经设低）。适合把随机的操作、随机的内容试几万遍，第 8 次找到的闪退大多是用它们找到的。

不改 App 和核心库的代码。做出来的东西和记录都在 `macos/app/build/probes/`（不进 git），用完 `./host.sh clean` 可以全部删掉。不碰用户的剪贴板、设定、输入法。

## 怎么用

| 想做的事 | 命令 |
|---|---|
| 第一次（App 的代码改了以后也要） | `./host.sh make`；只用核心库的话 `./core.sh lib` |
| 编译并运行一个小程序 | `./host.sh build reach` → `./host.sh run reach` |
| 不出画面地跑 `../unit/*.swift` 的测试 | `./host.sh build unit` → `./host.sh run unit testS188_RandomMacros` |
| 换着种子一直跑 | `./host.sh loop 41 60 macrofuzz {} 400`。找到问题时（记录里有「NG」「★」开头的行），小程序的返回值是 3，`loop` 最后写出有问题的种子有几个 |
| 同时检查内存错误 | `./host.sh make asan`、`./host.sh build unit asan` → `ASAN=1 ./host.sh loop 1 20 unit testS191_RandomSettings` |
| 量时间 | `./host.sh make opt`、`./host.sh build speedgrid opt` → `OPT=1 ./host.sh run speedgrid`。不带 `opt` 做出来的没有优化，会慢 3〜5 倍，量出来的时间不能用（第 8 次就因此误报过一次） |
| 核心库的小程序 | `./core.sh build fuzz` → `./core.sh run fuzz-asan <工作文件夹> 1 1000 60` |
| 核心库的全部单元测试，检查内存・线程 | `./core.sh tests asan`、`./core.sh tests tsan` |
| 用正式版的编译方式跑 App 的单元测试 | `./bundle.sh make release` → `./bundle.sh run release`（只跑一部分时后面写类名） |
| 有没有在别的线程里碰画面的部件 | `MTC=1 ./bundle.sh run release` |
| 用检查内存・线程的编译方式跑 App 的单元测试 | `./bundle.sh make asan` → `RELRUN_PARTS=4 ./bundle.sh run asan`（`tsan` 也一样）。找到问题时不会停，记录里找「AddressSanitizer」「ThreadSanitizer」 |
| 旁边一直开着别的窗口时，单元测试还通过吗 | `RELRUN_EXTRA=2 ./bundle.sh run debug`。测试忘了关的窗口会自动关掉并写进记录（`RELRUN_KEEP=1` 时不关，只写） |
| 静态检查 | `./core.sh analyze` |
| 读闪退记录 | `python3 crash-report.py "Sakura Note" 5` |

## 用 App 部件的（`app/`）

| 名字 | 检查什么 |
|---|---|
| `reach` | 所有设定画面・对话框里，看得见、能用的控件点下去有没有真的点到（有没有被别的控件盖住） |
| `taborder` | 用 Tab 键能不能走到全部控件，顺序对不对 |
| `newwin` | 改设定以后，已经打开的窗口和重新打开的窗口看起来是不是一样（逐个设定） |
| `colors` | 『カラー』的每一项在正文・小地图・行号里有没有起作用 |
| `csync` | 改了很多次的文书，颜色和折行是不是和重新打开的一样 |
| `mmcap` | 小地图只重画一部分的结果，是不是和全部重画一样 |
| `fontdark` | 深色模式时 macOS 自己的面板是不是也变深 |
| `quotes` | macOS 的自动替换（引号・拼写等）在哪些输入框里开着 |
| `dnd` | 拖动选中的文字，和自己算出来的答案比较 |
| `panes [字号 …]` | 分割・改窗口大小以后，每个画面是不是都从整行开始显示。`PROBE8_HEIGHTS=1`：窗口高度从 260 到 700 点一点一点试；`PROBE8_OTHERS=2`：旁边开着 2 个窗口；最后加 `-AppleShowScrollBars Always`：滚动条一直显示 |
| `dropf`・`dropg` | 放下文件・文件夹，放到 Grep 的「フォルダー」栏 |
| `moved`・`moved2` | 编辑途中文件被改名・移动・删除・换掉。`INPLACE=1`：把文件开进空的窗口（S278）；`READD=1`：开完以后向 macOS 重新登记一次；`ONLY=ABCH`：只跑这几种 |
| `ntabs` | macOS 自带的标签（全屏时打开第 2 个文件会用到）：切换・分割・预览・改大小・一个一个关 |
| `samefile` | 用不同写法的路径打开同一个文件（大小写・濁点的分解形・链接的文件夹・硬链接），会不会开成两份 |
| `pastefile` | 粘贴 Finder 里复制的文件、图片、RTF 等（只用自己的剪贴板） |
| `recent` | 打开的文件会不会进 macOS 的「最近使った項目」 |
| `links` | 符号链接和 Finder 的替身，用 8 种方法打开 |
| `vol` | exFAT・FAT32・HFS+ 的盘，编辑途中被拔掉（磁盘映像要自己准备） |
| `propfont <输出文件夹>` | 换成各种字体（等宽・不等宽）时，字的位置和画面 |
| `glyphs <输出文件夹> [字体名 大小]` | 特别的字（分解形的浊点、表情、异体字、阿拉伯文・泰文等、看不见的字）怎么画、占几格、← → 怎么走 |
| `winsize <输出文件夹>` | 4 种分割 × 5 种大纲位置 × 工具栏等的有无，把窗口缩到很小再放大：画面能不能恢复原样；大窗口的速度（量时间用 opt） |
| `speedgrid [宽x高,…] [行数,…] [设定名]` | 12 种显示设定 × 文件长度 × 窗口大小，打字・换行・光标・选择・滚动・撤销各要多少毫秒（用 opt） |
| `minimaprows [高,…] [行数,…] [map\|none]` | 每打一个字，编辑画面和小地图各重画了多少（S280） |
| `bgscroll [位置,…] [0/1 四个,…]` | 背景图片的位置 × 「Repeat」「Scroll」的组合：滚动、打字、改大小以后，画面和重新画的一样不一样（S281） |
| `bgscroll guides [线的名字]` | ノート線・指定桁縦線・折り返し桁縦線 在滚动以后有没有画全（S283）。环境变量 `ROWS`（行数）、`WIDE`（最长一行的桁数）、`COLUMN`（折り返し桁）；`ROWS=10 WIDE=110 COLUMN=115` 能重现 |
| `newdefault` | 「デフォルトの文字コード・BOM・改行コード」× 新文件和空文件：保存出来的字节对不对 |
| `savemark` | 保存以后行号的粗体有没有变回来（S214）；インクリメンタルサーチ里打字、用输入法时，标尺上光标的标记对不对（S282） |
| `unit testS195_RandomCommandsResidue` | 随机执行命令，每次都把画面和重新画的比较。`PROBE8_SECONDS=600` 是跑多久，`PROBE8_SEED=47` 是从第几个文件开始（重现结果里写的「种子」）；加上 `PROBE8_LOOKS=1`，颜色・折行・行间・小地图・背景图片等显示设定也随机换；`PROBE8_SKIP_KNOWN=1` 不用清单里已经有问题的设定。图片在临时文件夹的 `probe8-shots/` |
| `casevol <文件夹>` | 区分大小写的盘（磁盘映像要自己准备）：A.txt 和 a.txt |
| `fullini <文件夹> [change]` | 磁盘满了的时候（磁盘映像要自己准备），退出时设定文件怎么样 |
| `keys2 [front [all]]` | Caps Lock、小键盘、特殊的键。`front` 会真的变成最前面的 App，界面测试在跑的时候不能用；加上 `all` 会把全部的键和 ⌃ ⌥ ⇧ fn 的组合都按一遍（约 2 分钟），看有没有控制字符插进文字里 |
| `imefuzz [最初の種] [最後の種] [手数]` | 输入法用的接口（未确定文字・确定・再変換・元に戻す）随机试，和简单的模型比 |
| `migemo <辞書の zip> [単語の数] [組]` | 增量查找 3 种（普通・正则・MIGEMO）：词典里的词用罗马字能不能找到，乱打会不会闪退。词典用 `externals/cmigemo-dict/cmigemo-dict-utf-8.zip` |
| `xattrenc` | 文件上的文字编码记号（`com.apple.TextEncoding`）保存后怎么样 |
| `rovol` | 只读的盘（磁盘映像要自己准备）：打开・打字・保存 |
| `rec` | 键盘宏录下来的和再执行的结果是不是一样 |
| `macrofuzz` | 给宏函数传奇怪的参数会不会闪退。闪退以后用 `app/shrink.py` 把宏缩短 |
| `script` | 执行一个小剧本（按键・命令・输入）并写出状态。想马上确认一件小事时用 |
| `mouse`・`jumprun` | 和 Windows 版对照（`../../compare-mouse`・`../../compare-work`）时 Mac 这边的程序 |
| `focus` | 「マクロ実行中」的窗口会不会抢走键盘 |
| `hold` | 一直按住一个键时会怎样。**会真的变成最前面的 App，界面测试跑着的时候不要用** |

## 只用核心库的（`core/`）

| 名字 | 检查什么 |
|---|---|
| `fuzz` | 随机编辑：撤销・重做能不能回到原来的内容，排版和重新排版的结果是不是一样 |
| `rlfuzz` | 替换・全部替换・在范围里替换 |
| `encfuzz`・`cpfuzz` | 坏掉的字节、全部代码页：打开 → 保存 |
| `filefuzz`・`inifuzz`・`sjisfile` | tags・词典・规则・导入用的文件・设定文件坏掉时，或者文字编码不对时 |
| `mixfuzz` | DIFF・宏的解析・打印排版・`$` 的展开等 |
| `outfuzz`（用 `.py` 启动）・`outline`・`longword`・`htmlp`・`cobol1` | 大纲解析：随机的文书・很长的名字・很深的嵌套 |
| `diffcheck` | DIFF 算得对不对、是不是最短 |
| `uufuzz` | uudecode・Base64 解码 |
| `pmatch` | 文件名条件（`*`・`?`）的比较方法 |
| `colordisp` | 画面上的颜色和「带颜色的 HTML 复制」是不是一样 |
| `bigfile` | 打开 2 GB 以上的文件：行数、中间和最后的行、改一个字再保存（要 8 GB 左右的内存，单独运行） |
| `regex`・`onechar`・`utf7`・`sortbox`・`width3` | 找到的闪退・错误的最短重现方法 |

## 要注意的

- 新的小程序要从 `host.swift` 的 `startHost()` 开始（里面处理好了：不抢键盘、`NSPasteboard.general` 换成自己的（第 8 次有一个程序没做，把用户的剪贴板清空了）、不出画面）。不用它而在界面测试期间启动 App 的程序，会让正在打开的菜单关掉，界面测试就停在那里。
- 环境变量 `DYLD_*` 经过 `nice`・`taskpolicy` 就没有了。用到画面部件的程序用 `taskpolicy -b` 会慢 10 倍以上，所以用 `nice`。
- 有的闪退只在正式版的编译方式里出现（第 8 次的 S183・S240）。`run-tests.sh` 是 Debug 版，所以也要跑 `core.sh` 的 `-rel` 和 `bundle.sh … release`。
- 检查线程的版本在结束时可能会 abort，不算测试失败。
- **同一个小程序不要同时跑两个，里面有改字体的操作时**：字体的设定按程序的编号（Bundle ID）保存，两个一起跑会互相改字号（12 月 26 日，因此误以为分割画面的修正没有起作用）。`bundle.sh` 已经让每个版本、每一份用不同的编号，可以同时跑。
- macOS 有时把一样的闪退合成一份记录（记录的份数不等于闪退的次数）。
