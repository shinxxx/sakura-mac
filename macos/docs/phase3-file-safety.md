# 阶段 3：文件的安全功能（计划第 46 步）

原版保存时的备份（CBackupAgent）、自动保存（CAutoSaveAgent）、文件更新的监视（CAutoReloadAgent・CDlgFileUpdateQuery）做成 Mac 版。

1. **核心库（commit ff0b0ac）**：原版 `CBackupAgent::FormatBackUpPath`・`MakeBackUp`・`OnPreBeforeSave` 移到 `macos/core/api/Backup.cpp`；
   桥接层 `BackupCore`・`BackupHandler`。CI 的 `backup-windows` 用官方版 sakura.exe 做同样的备份，与 `data/backup/expected.txt` 比较。
2. **App**：`macos/app/Sources/FileSafety.swift`（确认的对话框、自动保存、更新的监视）、`FileUpdateQueryDialog.swift`（「ファイルが更新されました」）、
   `SakuraDocument.swift` 的保存流程。

## 保存时的备份（原版 CBackupAgent）

| 行为 | 原版 | Mac 版 |
|---|---|---|
| 时机 | `CDocFileOperation::DoSaveFlow`：保存前的检查（CCodeChecker）之后、保存前的自动执行宏之前（`NotifyPreBeforeSave`） | 相同：`SakuraDocument.save(to:…)` 里 `confirmSave` 之后、`nMacroOnSave` 之前 |
| 对象 | 保存的目标文件（`pSaveInfo->cFilePath`）存在时 | 相同。名前を付けて保存到别的已有文件时备份那个文件；新文件不做 |
| 文件名的书式 | .bak、元の拡張子を保存、連番 .b00～、日付・時刻、詳細設定（$0～$9、*、%Y 等） | 相同（核心库，与 Windows 官方版对照）。`*`（换成扩展名）和 `?` 只换书式里写的：Mac 的文件名・文件夹名里也能用这两个字，换整个路径的话会变成别的地方，扩展名只有 `*` 时还会停不下来（1.0.2，卡死测试） |
| 指定フォルダー | 相对路径从当前文件夹算 | **从文件所在的文件夹算**（Mac 的 App 没有有意义的当前文件夹） |
| リムーバブルメディアのみ・ごみ箱 | `GetDriveType`：リムーバブル・CD・网络驱动器不是本地 | `IsLocalDrive`（`statfs` 的 `MNT_LOCAL`）：只有网络卷不是本地，外接磁盘也算本地 |
| 作成前に確認する | `MB_YESNOCANCEL \| MB_ICONQUESTION` | `NSAlert`（はい・いいえ・キャンセル，Esc 是キャンセル）。いいえ：不做继续保存；キャンセル：中止保存 |
| ごみ箱に放り込む | 复制后 `SHFileOperation` 删到回收站，确认是 はい・いいえ | 复制后 `FileManager.trashItem` |
| 失败时 | 「バックアップの作成に失敗しました．元ファイルへの上書きを継続して行いますか．」 | 相同（核心库问，App 显示） |
| 题目为空的确认（TopConfirmMessage） | 题目是 App 名 | 相同（`CommonSettingsPages.appName`） |
| 文件的锁 | 备份前后解除・恢复锁 | Mac 版不锁文件，没有这一步 |
| 沙盒 | 无 | 第一次在一个文件夹做备份时，用「開く」面板请用户允许那个文件夹（没有时是上一层：原版只建一层文件夹），记安全书签。不允许也继续（做不成，按上一行问是否继续） |

## 自动保存（原版 CAutoSaveAgent・CPassiveTimer）

| 行为 | 原版 | Mac 版 |
|---|---|---|
| 设置 | 共通設定『ファイル』「自動的に保存する」（`bBackUpType2_Opt1` 的 BKUP_AUTO 64）、「間隔は ○ 分ごと」（`bBackUpType2_Opt3`，1～35791） | 相同 |
| 计时 | `CPassiveTimer`：无效→有效时重新开始计时，编辑窗口的 500 ms 计时器每次调查 | 相同（`PassiveTimer`，每个文档一个 500 ms 的计时器） |
| 保存 | 时间到了、修改过、有文件名时 `FileSave()`（与「上書き保存」相同）；保存中停止计时器 | 相同（`save(withDelegate:…)`，与 ⌘S 相同的流程：保存前检查、备份）。保存结束后恢复 |
| 设置改了 | `ReloadAutoSaveParam` | 文档打开时、共通設定 OK 时（`commonSettingsDidChangeNotification`） |
| 模态对话框中 | 计时器的消息照常处理 | 表单（sheet）或模态对话框显示时不保存，关闭后保存 |

## 文件更新的监视（原版 CAutoReloadAgent・CDlgFileUpdateQuery）

| 行为 | 原版 | Mac 版 |
|---|---|---|
| 调查的间隔 | `CEditWnd::OnEditTimer`：500 ms 的 6 次一次（3 秒），鼠标没有拖动时 | 相同 |
| 条件（_ToDoChecking） | 「更新の監視」on、不是 WU_NONE、没有暂停、排他制御是「しない」、编辑窗口是活动窗口、有文件名、有时间戳 | 相同，只是**不看「排他制御」**（Mac 版不锁文件）。活动窗口：App 在前面且这个窗口是 key window |
| 比较 | 打开・保存时记下的 FILETIME 与文件的不同（变旧也算） | 相同（打开・开き直す・保存时记下 `Date`）。打开时记的是开始读以前的日期（1.0.2，第 4 次卡死测试）：以前记的是读完以后的，读大文件的途中别的程序写进去的行没有读到、也不提示，再保存就没有了。原版也是打开文件时记 |
| WU_QUERY | 对话框「ファイルが更新されました」（模态） | 相同的布局（`Resources/FileSafetyDialogs.json`，从 IDD_FILEUPDATEQUERY 生成），模态 |
| 对话框的回答 | 再読込→重新读入、WU_QUERY；閉じる/Esc→WU_QUERY；以後未編集で再読込→重新读入、WU_AUTOLOAD、延迟计数 0；以後通知メッセージのみ→WU_NOTIFY；以後更新を監視しない→WU_NONE | 相同 |
| WU_NOTIFY | 状态栏「★ファイル更新 hh:mm:ss」（文件的更新时刻） | 编辑区左下的状态消息（第 44 步的 StatusMessage），4 秒后消失 |
| WU_AUTOLOAD | 未编辑时不问直接重新读入；编辑过时问。`nAutoloadDelay` 次以后才调查 | 相同 |
| 保存中 | `OnBeforeSave` 暂停，`OnAfterSave` 恢复；名前を付けて保存后回到 WU_QUERY | 相同 |
| 读入时 | `CEditDoc::InitDoc` 回到 WU_QUERY（開き直す、閉じて(無題) 等） | 相同 |
| NSDocument 自己的检查 | — | NSDocument 保存时会出「ほかのアプリケーションで変更されました」：保存前把 NSDocument 记的日期换成文件现在的日期，不出（原版保存时不确认）。`presentedItemDidChange` 什么也不做（不自动重新读入） |

## 保存写到一半停下时，保住原来的内容（Mac 版独有。1.0.2，卡死测试）

保存和原版一样：先把原来的文件清空，再直接写进去。写到一半 App 结束了（被强制退出等）或者磁盘满了，原来的内容和新的内容就都只剩一部分。
所以写之前先留一份原来的内容（`macos/app/Sources/SaveProtection.swift`，`SakuraDocument.writeSafely` 里用）：

| 时候 | 做什么 |
|---|---|
| 开始写之前 | 把原来的文件留一份在 `SaveProtection/`（设置文件夹里，哪个プロファイル都用同一个）。同一个磁盘（APFS）上是 `clonefile`：500 MB 约 2 毫秒，也不占地方。做不了克隆的地方（别的磁盘、U 盘、网络盘）只留 8 MB 以下的，更大的和以前一样直接写 |
| 写好了 | 删掉留的那份 |
| 没写成 | 把内容和修改时间恢复成保存之前的。磁盘满了写不回去时，用不占地方的克隆换上。错误的对话框里写明「ファイルは、保存を始める前の内容に戻しました。」。连恢复也做不到时那份留着，写明下次启动时可以恢复；到 App 结束为止，再保存这个文件时继续用那份（不把写坏的当成原来的），保存成了就删掉 |
| 写到一半 App 结束了 | 下次启动时，打开文件之前问「前回、「%@」の保存が途中で止まりました。保存を始める前の内容に戻しますか?」，写出两边的大小和时刻：「保存を始める前に戻す」「あとで決める」（Esc，下次启动时再问）「今のファイルのままにする」。没有写的权限时选一个地方另存。选了「あとで決める」以后文件又保存过的，下次问的时候写明「そのあとで変更されています」，return 键换成「今のファイルのままにする」 |

- 恢复只换文件的内容，权限、扩展属性不变。只有用克隆换上时硬链接会断。
- 留的那份里有用户文件的内容：只在本机的 App 文件夹里，保存完就删。用扩展属性记着原来的路径和安全书签（文件移动、改名了也找得到）；拿着的期间加着 `flock`，别的 Sakura Note 正在保存的不会当成停下的。
  「名前を付けて保存」盖掉别的文件时，记的是被盖掉的那个文件。连路径也记不下来时（磁盘满了）不留，和以前一样直接写。
- 保存时要有放得下新内容的空闲空间：留的那份还占着原来的地方（以前先清空原来的文件，几乎满了的磁盘也能保存）。先写到临时文件的别的 Mac App 也一样。
- 启动时：和现在的文件一样的（还没开始写就结束了）直接删，不问。两边的内容按 4 MB 一块比较，文件没有变过就用上次的答案（`SaveProtection.isSame`。1.0.2，第 4 次卡死测试：以前每问一次就全部重新比较，留着 5 份各 1 GB 时启动要 134 秒，现在 2.8 秒）。文件所在的磁盘没接着时不问（也不去连网络盘），接上以后再问，30 天后删掉。
- 磁盘满了却当成保存成功：原版的 `CStream::Close` 不看 `fclose` 的结果，最后几 KB（小文件是全部）没写进去也不知道。Mac 版关闭之前先把剩下的写出去，写不出去就是保存失败（核心库 `FinishWriting`）。

## 与原版不同的地方

- 保存写到一半停下时恢复原来的内容，磁盘满了一定告诉用户（上一节）。
- 指定フォルダー的相对路径从文件所在的文件夹算。
- 沙盒：备份的文件夹第一次要用户允许。
- リムーバブルメディアのみ 的判断用 `IsLocalDrive`（`statfs` 的 `MNT_LOCAL`）：外接磁盘也算本地，只有网络卷算「リムーバブル」。
- 不锁文件：「排他制御」不起作用，更新的监视也不看它。
- 「★ファイル更新」显示在编辑区左下（Mac 版还没有状态栏）。
- 「ファイルが更新されました」的文件名栏按字折行；两行放不下的长路径（沙盒容器里的深路径等）把栏加高，下面的控件和对话框跟着下移，文件名总能看到（原版的栏是固定的 25 对话框单位）。

## 测试

- 核心库 `test-mac-backup.cpp`（书式、作成、确认、ごみ箱、`BackupWindowsComparison` 与官方版的对照）。
- App `FileSafetyTests`（19 个）：保存时的备份（各种类、确认的 はい・いいえ・キャンセル、ごみ箱、失败、另存为）、
  外部修改后保存不出 NSDocument 的确认、自动保存（换掉时钟）、更新的监视的每个回答、延迟、暂停、条件、计时器的 6 次、对话框的文字和按钮。
- App `SaveProtectionTests`（保存写到一半停下：恢复、恢复不了、再保存、磁盘满、做不了克隆的磁盘、启动时的询问的每个回答、别的进程正在保存、移动过的文件、没接着的磁盘、用「名前を付けて保存」盖掉别的文件的途中、记录写不下和读不懂、「あとで決める」以后又保存过、同一个文件留着两份）。
  核心库 `MacHangTest.SavingFailsWhenTheLastBytesCannotBeWritten`（磁盘满）。
- 界面测试 `testFileUpdateQueryReload`、`testFileUpdateAutoload`、`testBackupOnSave`、`HangFixUITests.testRestoreAfterQuittingWhileSaving`（保存到一半结束 App，再启动后恢复）。

## 截图

- ![](images/step46/01-file-update-query-unmodified.png)
  「ファイルが更新されました」对话框（文档未修改）：长路径按字折行完整显示，问「再ロードしますか?」。
- ![](images/step46/02-file-update-query-modified.png)
  同一对话框（文档已修改）：提示「再ロードを行うと変更が失われますがよろしいですか?」。
- ![](images/step46/03-notify-status-message.png)
  选「以後通知メッセージのみ」后，外部修改只在编辑区左下显示「★ファイル更新 10:21:16」，标题栏带「(更新)」。
- ![](images/step46/04-common-settings-backup-page.png)
  共通設定的「バックアップ」页：保存时备份、各种备份方式、指定フォルダー、ごみ箱、作成前に確認する。
- ![](images/step46/05-backup-confirm.png)
  「バックアップ作成の確認」对话框：显示原文件 → 备份文件的路径，按钮 キャンセル・いいえ・はい。
- ![](images/step46/06-backup-confirm-dustbox.png)
  同一确认对话框（开了「ごみ箱に放り込む」）：多一行「作成したバックアップファイルをごみ箱に放り込みます。」，按钮只有 いいえ・はい。
