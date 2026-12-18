# 1.0.1：打开・保存的文件不带隔离标记

**结论**：给 App 加了沙盒权限 `com.apple.security.files.user-selected.executable`。加上以后，Sakura Note 打开、保存、另存的文件和保存时的备份都不再被系统贴上隔离标记（`com.apple.quarantine`），给某个文件单独指定「打开方式」后在 Finder 双击也不会被拦。版本号改成 1.0.1（1.0.0 在 2026-12-18 已提交审核，用户决定不撤回）。

## 现象（1.0.0，2026-12-18 用户的 Mac，TestFlight 版）

用 Sakura Note 打开过桌面上的一个 .txt 以后，在 Finder 双击它，系统弹出「未打开“…”。Apple 无法验证“…”是否包含可能危害 Mac 安全或泄漏隐私的恶意软件。」，按钮只有「完成」和「移到废纸篓」。App 的签名没有问题，被拦的是文档。

## 原因

两件事叠在一起：

1. **沙盒给文件贴隔离标记**。沙盒里的进程用写方式打开一个文件，内核就给它贴上 `0082;时间;Sakura Note;`。
   1.0.0 只是打开文件也会贴：打开时为了「最近使ったファイル」建可读写的安全书签（`SecurityScopedBookmarks.swift` 的 `remember`），
   AppKit 登记系统的「最近使用的项目」（`noteNewRecentDocumentURL`）时也建一个，两处都在 `__CFURLCreateBookmarkData` 里用 `O_RDWR` 打开文件。
   保存当然也会贴。只读文件不会被贴。App 自己去不掉标记（`removexattr` 返回 `EPERM`）。
2. **系统拦带标记又带单个文件绑定的文档**。macOS 15.4 起，带隔离标记的文档如果有单个文件的「打开方式」绑定（`com.apple.LaunchServices.OpenWith`），
   而且指向的不是这类文件的默认 App，Launch Services 把它算成 `LSRiskCategoryHasRedirectedBinding`，Gatekeeper 就拦。
   这是系统的行为（Apple 开发者论坛 thread 795994）。Sakura Note 是这类文件的默认 App 时不拦，`LSHandlerRank` 是哪一种都一样。

第 2 件 App 管不了，所以解决第 1 件：不让文件被贴标记。

## 做法

`macos/app/Config/SakuraMac.entitlements` 加一项：

```xml
<key>com.apple.security.files.user-selected.executable</key>
<true/>
```

Apple 的文档（Accessing files from the macOS App Sandbox）：要在用户选的位置写程序，就加这项权限。有了它，App 写的文件不带隔离标记（论坛 thread 856817 里 Apple 的工程师的说明）。
文本编辑器要编辑、保存 .sh、.command 等脚本，正是这项权限的用途；系统自带的 TextEdit 也有这项权限。

在用户的 Mac 上用本地沙盒签名的测试版和临时文件对比过（A 是原来的权限，B 是加了这项的）：

| 操作 | A | B |
| --- | --- | --- |
| 只打开干净的 .txt 再退出 | 贴上标记 | 没有标记 |
| 打开、修改、上書き保存 | 有标记 | 没有标记 |
| 新建文档，名前を付けて保存 | 有标记 | 没有标记 |
| 带执行位的 .sh 保存 | 有标记 | 没有标记；执行位、其他属性、Finder 标签都在 |
| 保存时生成的 .bak 备份 | 都有标记 | 都没有标记 |
| 加单个文件的「打开方式」绑定后双击 | 被拦 | 正常打开 |
| 已经带标记的文件，打开或保存 | 标记还在 | 标记还在 |

加了权限以后书签和「最近使用的项目」都不用改。

## 没有解决的

- **已经带着标记的文件**（1.0.0 贴的、别的沙盒 App 贴的、从网上下载的）：标记留着。App 去不掉；
  用「写临时文件、抄属性、改名覆盖」的保存方式可以在保存时去掉，但会换掉文件本身（硬链接断开等），
  还会把下载文件的安全标记一起去掉，所以没有做。用户自己可以在终端用 `xattr -d com.apple.quarantine 文件` 去掉。
- 用户用「显示简介 > 全部更改」把 Sakura Note 改成默认 App 的情况没有实测（要改用户的系统设置）。

## 审核

审核员可能问这项权限的理由。`macos/store/review-notes.txt` 的权限一行写了理由，`check_store.py` 检查这句话在。

## 测试

- App 单元测试 `HelpTests.testEntitlementForUnquarantinedDocuments`：权限清单里有这一项（GitHub CI 也运行）。
- 界面测试 `SakuraMacUITests.testSandboxedOpenAndSaveLeaveNoQuarantine`：沙盒签名的 App 用对话框打开文件、上書き保存、名前を付けて保存、退出，
  每一步之后文件都没有 `com.apple.quarantine`。只看属性，不从 Finder 打开，不会弹出系统的提示框。只在 `macos/tools/run-tests.sh` 里运行（要沙盒签名的 App 和系统的文件对话框）。
- 上传前的检查 `macos/tools/release/check-release.sh`：签好名的 App 里有这项权限。
