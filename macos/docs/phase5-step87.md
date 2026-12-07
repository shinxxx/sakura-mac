# 第 87 步：修正第 86 步找到的置换差异 13 组

第 86 步（`phase5-step86.md`）的差异表 13 组（282 项）按原版 v2.4.3 的源码修正。

## 做法

以前 Mac 版的置换都在逻辑位置上做（相当于原版的 bFastMode），矩形选择是把每一行的矩形部分当作选择范围从下往上换。
原版在「選択範囲」和「クリップボードから貼り付ける」时不用 bFastMode，而是在排版位置上一边移动键盘光标一边置换（Command_REPLACE_ALL），
置換（1 个）也一样（Command_REPLACE）。所以这一步把这部分照原版移植进核心库：

- 核心库新增 `Document::ReplaceAllLayout`・`ReplaceNextLayout`。里面的 `LayoutView` 模仿原版 CEditView 的一部分：
  キャレット（レイアウト位置和逻辑位置分别保存，和原版 CCaret 一样有时不一致）、选择（m_sSelect）、
  Command_SEARCH_NEXT・Command_INSTEXT（行模式贴付）・Command_PASTEBOX・ReplaceData_CEditView・InsertData_CEditView・DeleteData。
- 矩形的范围检查（ptOld・colDif・linDif・boxRight・raggedLeftDiff）、普通选择的终点调整（ptColLineP）、正则的一括置换・连续置换、
  前に挿入・後に追加・行削除，都照原版的顺序。
- App：「選択範囲」有选择（矩形・宽 0 的选择也）时、「クリップボードから貼り付ける」时的すべて置換，以及所有的「置換」，都用新的处理。
  文件全体的すべて置換（不贴付）还用以前的处理（和原版一致）。
- 剪贴板：矩形复制的文字按矩形贴付、行复制的文字按行模式贴付（共通設定「矩形コピーのテキストは常に矩形貼り付け」「ラインモード貼り付けを可能にする」），
  空的文字也照样置换（原版不出消息框）；剪贴板里没有文字时才出「クリップボードに有効なデータがありません！」。
- 宏用的值：置换后的选择保留原版的起点・终点（反向的也，`replaceSelectionLayout`），
  「前に挿入」后找不到下一个时原版的逻辑位置不更新，`$x`・`$y` 也照样（`staleCaretLogic`）。

## 修了什么

| 番号 | 内容 | 结果 |
| --- | --- | --- |
| 1 | 选择到下一行行头后的选择终点 | 终点留在 5:1 |
| 2 | 置换后行变多时的光标 | 在选择终点（行末之后，逻辑位置在换行前） |
| 3 | 矩形选择置换后撤销的光标 | 回到最初置换的位置（矩形左上） |
| 4・5 | 矩形里的 `^`・零宽・跨行・相邻的匹配 | 和原版相同（原版的范围检查） |
| 6 | 矩形里行数变化 | 和原版一样按原来的行号处理 |
| 7 | 置換（1 个）在矩形选择时 | 从矩形开头找 |
| 8・9 | 矩形・行模式的剪贴板 | 矩形贴付・在匹配行的上面插入 |
| 10 | 空的剪贴板 | 当作空字符串，不出消息框；插入・追加也记一步撤销 |
| 11 | 行削除后的选择 | 起点不变，到文件尾的选择反向留着 |
| 12 | 前に挿入＋最后一个匹配 | $x 在插入的文字后面 |
| 13 | 宽 0 的选择＋選択範囲 | 什么都不置换 |

## 测试

- 核心库 `macos/core/tests/test-mac-replace-step87.cpp`：番号 1〜3・7〜10・12・13 各一个；
  `DumpForCompare`（`SAKURA_STEP87_DUMP=文件` 时）用核心库跑对照宏的すべて置換・置換 1332 项，和保存的原版数据比较：差异 0。
- App `macos/app/Tests/Step87Tests.swift`：通过宏验证番号 1〜13。
- compare86-mac 和保存的原版数据比较（见下）。

## 对照结果

- compare86-mac（第 1 次，提交 29d4468）：1419 项里差 1 项（`ReplaceAll.deleteLine.reHead@boxCut`）。
  原版矩形选择在行削除后起点的行会在终点的行之后（`sel2(2:15-1:78)`），Mac 版把两点按前后排了。
  改为置换后保留原版的两点顺序（`replaceBoxSelection`，矩形的两点变了就不用），加了 App 测试 `testDeleteLineInBoxKeepsSelectionOrder`。
- 对照宏运行时间：Windows 22.5 秒（保存的数据），Mac 2.4 秒。

## 代码审查（/code-review）

- 「前に挿入」で残した原版のロジック位置（`staleCaretLogic`）が、キャレットが動いて同じ位置に戻ったときにまた使われる → キャレットが動いたら消す（原版も MoveCursor で作り直す）。App 测试 `testStaleLogicCaretClearedWhenCaretMoves` を追加。
- 置換の後の選択のレイアウト位置（`replaceSelectionLayout`・`replaceBoxSelection`）はフォントの大きさなどで再レイアウトしても残る：既存の `selectionAnchorLayout` と同じ扱いなので今回は直さない。
