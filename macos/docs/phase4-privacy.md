# 第 52 步：隐私材料（隐私清单和 App 隐私标签）

## 隐私清单（`macos/app/Resources/PrivacyInfo.xcprivacy`）

App Store 要求 App 里有隐私清单（放进 App 的 `Contents/Resources/`）。内容：

| 项目 | 值 |
| --- | --- |
| 跟踪（NSPrivacyTracking） | 否 |
| 跟踪用的域名 | 无 |
| 收集的数据（NSPrivacyCollectedDataTypes） | 无 |
| 用到的「需要说明理由的 API」 | 下表 |

| 种类 | 用在哪里 | 理由 |
| --- | --- | --- |
| UserDefaults | 键位方案、窗口里的菜单栏、输入法等 App 自己的设置 | CA92.1（只在 App 自己里读写） |
| 文件的时间（stat、modificationDate 等） | 更新的监视（CAutoReloadAgent）、备份、ファイルのプロパティ、Grep、宏的 GetFileTime | C617.1（App 容器里的文件）、3B52.1（用户选的文件）、DDA9.1（显示给用户） |
| 系统启动后的时间（ProcessInfo.systemUptime） | 自动保存・更新监视的间隔 | 35F9.1（量 App 里经过的时间） |

- 原版 `IsLocalDrive`（备份到「リムーバブル・ネットワークのとき」的判断）的 Mac 版原来用 `statfs`。`statfs` 属于「磁盘空间」种类，
  但这个用途（判断是不是网络卷）没有可以申报的理由，所以改成 CoreFoundation 的 `kCFURLVolumeIsLocalKey`（`macos/platform/src/volume.cpp`）。结果相同。
- Onigmo、bregonig、C/Migemo 不用这些 API（测试也扫描）。Apple 的系统框架（AppKit、WebKit 等）不用申报。

## App 隐私标签（App Store Connect 的「App 隐私」）

回答：**不收集数据**（Data Not Collected）。依据：

- App 不连网：没有 URLSession、Network 框架、socket（测试确认）。`com.apple.security.network.client` 只是 WebKit 显示帮助时需要（第 49 步），帮助里的网页链接用浏览器打开。
- 没有统计、崩溃报告、广告等第三方 SDK；没有帐号。
- 打开的文件、设置都只在 Mac 上。保存时临时留的一份原来的内容（1.0.2，[phase3-file-safety.md](phase3-file-safety.md)）也只在 App 自己的文件夹里，保存完就删。

设置方法：App Store Connect →「App」→ 这个 App →「App 隐私」→「开始」→「你或你的第三方合作伙伴是否从此 App 中收集数据？」选「否，我们不从此 App 中收集数据」→ 存储 →「发布」。
还要填「隐私政策网址」（App Store 的所有 App 必须有）：第 53 步做商店资料时一起准备。

## 自动测试

- 单元测试 `PrivacyManifestTests`：
  - 不跟踪、不收集数据、没有多余的键。
  - 扫描源代码（App、桥接层、平台层、核心库、`sakura_core`、Onigmo・bregonig・C/Migemo）里的「需要说明理由的 API」，种类与清单完全一致；理由是 Apple 为这个种类定的代码。
  - 没有用磁盘空间的 API（`statfs` 等）。
  - App 不连网（URLSession、Network、socket 等）。
  - `project.yml` 把 Resources 的文件（含清单）放进 App。
- 核心库测试 `MacIoTest.IsLocalDriveForLocalAndMissingPaths`：`IsLocalDrive` 的新实现。
- `check-release.sh`（CI 的本机签名 Release、上传前）：App 里有 `PrivacyInfo.xcprivacy`，格式正确，不跟踪、不收集数据。
