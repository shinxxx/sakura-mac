# 第 54 步：审核备注

App Store 审核员看的备注（App Store Connect 的「App 审核信息 > 备注」）放在仓库里，用 `store.sh upload` 放上去。
审核员最可能问的是：沙盒下哪些功能不能用、为什么要网络权限、宏会不会执行下载的代码（审核指南 2.5.2）。备注先回答这些。

## 文件

| 文件 | 内容 |
| --- | --- |
| `macos/store/review-notes.txt` | 备注（英文，4000 字以内） |
| `macos/tools/store/check_store.py` | 备注的检查（`check_review_notes`，商店资料的检查里一起运行） |
| `macos/tools/store/test_check_store.py` | 检查的测试（备注少了必须的内容、菜单名写错、写了联系方式时能发现） |

## 备注写的内容

1. 是什么：Sakura Editor 的移植版、不是官方版（zlib）、不需要帐号、不联网。
2. 怎么试：英文界面里的菜单项目（`File > "Open..."` 那样把名字放在引号里）。
3. 沙盒：文件只在用户选了以后读写（security-scoped bookmark 记住）；Grep・文件树只搜用户选的文件夹；
   启动别的程序的命令（外部命令、命令提示符、SQL*Plus、外部帮助、ctags、DLL 插件）Mac 版没有，菜单里是灰的。
   权限：用户选的文件（读写；1.0.1 起加上 executable，理由见 [phase6-quarantine.md](phase6-quarantine.md)）、App 的 bookmark、打印、network client（只因为帮助窗口用 WKWebView）。
4. 宏：键盘宏是用户自己的操作；JavaScript 宏是用户自己写、自己选的文件，在沙盒里的 JavaScriptCore 运行，只能调用编辑器的命令。
   不下载・不安装・不更新代码。
5. 隐私：不收集数据（隐私清单）。

## 自动检查（`check_store.py`，CI 和 run-tests.sh）

- 4000 字以内、只有英文（审核员读英文）
- 必须的内容都有：不是官方版、沙盒、security-scoped bookmark、network client 和 WKWebView、App 不联网、不下载代码、JavaScriptCore、不收集数据
- 引号里的菜单项目都是英文界面里真有的名字（原版英文语言包的字符串 + Mac 版的 `en.lproj/Localizable.strings`）
- 不写邮件地址・电话号码（联系人是个人信息，在网页上填）、不写别的平台的名字

## 只能在网页上做的

- 审核信息的联系人（姓名・电话・邮件）：App Store Connect →「App」→ Sakura Note →「macOS App」的 0.1.0 →
  「App 审核信息」→ 填「联系信息」→ 存储。`store.sh` 不发送、也不把它们放进仓库，没填时 `store.sh` 会提醒。
