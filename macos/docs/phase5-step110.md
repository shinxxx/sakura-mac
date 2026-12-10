# 第 110 步：核心库的 SakuraCore.cpp 按功能拆成 5 个文件（代码整理第 4 轮）

全面重测前的代码整理第 4 轮（`/mnt/project-files/reviews/2026-12-06-代码整理检查.md` 的第 4 项）。只搬位置，不改内容，行为不变。
第 3 轮（第 109 步）合并后的代码上重新检查后定的内容。

## 以前

`macos/core/api/SakuraCore.cpp` 有 8747 行：启动、剪贴板、设定的读写、文档、编辑命令、查找替换、光标移动、アウトライン、対括弧、
补完、宏、印刷……全在一个文件里。文件里已经用注释分好了段，但找东西、看差分、编译都慢（改一行要重新编译 8700 行）。
Grep・Print・Macro 等后来加的功能已经各有自己的文件，只有最早的这一个一直在变大。

## 现在

| 文件 | 行数 | 内容（原来的段） |
|---|---|---|
| `api/SakuraCore.cpp` | 约 2040 | 启动和结束、剪贴板、编码・换行符・命令名、菜单与按键分配、文档、颜色 |
| `api/SakuraCoreSettings.cpp` | 约 1350 | 导入设置、共通設定的读写、タイプ別設定一覧、強調キーワード、キー割り当て・メインメニュー・ツールバー・カスタムメニュー |
| `api/SakuraCoreEdit.cpp` | 约 1700 | 编辑命令 |
| `api/SakuraCoreSearch.cpp` | 约 1590 | 查找、替换、跳转（含第 87 步的レイアウト位置での置換） |
| `api/SakuraCoreView.cpp` | 约 1670 | 光标移动的目标、模式、アウトライン解析、対括弧、ブックマーク、インクリメンタルサーチ、DIFF差分表示、入力補完、マクロ、印刷、宏用的小命令 |
| `api/SakuraCoreImpl.h` | 约 500 | 这几个文件共用的东西（不对外）：`#include`、`Document::Impl`、几个小函数的声明 |

- 每一段原样搬到新文件，段内的顺序、注释都没有动。
- 几个文件都要用的 12 个小函数・变量（`ToLogic`・`FromLogic`・`ExtEolEnabled`・`LineColumnToIndex` 等）原来在无名命名空间里（只在一个文件内可见），
  现在从无名命名空间里拿出来，在 `SakuraCoreImpl.h` 里声明。定义还在原来的位置。
- `Document::Impl`、`PreparedPattern`、`SuppressUndoCaret`、`RemoveHiddenFunctions`（结构体・模板）搬到 `SakuraCoreImpl.h`。
- 对外的头文件 `include/sakura_core/SakuraCore.h` 没有变，桥接层和 App 不用改。

## 怎么确认「只搬了位置」

- 拆分用脚本做（按行号范围分配到各文件），不是手工复制。
- 拆分前后把所有非空行当作一个集合来比：少了 3 行（一个不再需要的前向声明、一对空了的 `namespace { }`），
  多出来的只有各新文件的文件头、`#include`、`namespace sakura::core { }` 和 `SakuraCoreImpl.h` 里的声明。函数体一行不差。
- 拆分前后编译出来的符号表（`nm`）对比：对外的符号完全相同，只多了上面那 12 个从无名命名空间拿出来的名字；
  这 12 个名字和核心库其它文件里的名字没有重名。
- 5 个文件里没有 `#if`，所以在 Linux（clang）上编译通过就等于全部代码都编译过。
- 核心库单元测试、App 的单元测试・界面测试、和 Windows 原版的对照（CI）全部照旧。
