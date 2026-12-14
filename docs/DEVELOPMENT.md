# 开发与验证

Xcode 26 / Apple SDK；包级 Swift 5 语言模式，`YubaiCore` 单目标为 Swift 6（严格并发检查）；最低 iOS 26，只做 iPhone。`Package.swift` 声明 macOS 15（`ScrollPosition` 需 macOS 15）并保留 `#if os(iOS)` 外壳，仅用于在 Mac / CI 上跑 `swift test`（`YubaiAppTests`）；App 本身无 Mac 版。Linux 的 Core 构建与单元测试走下方 SwiftPM 路径；Apple 应用与 UI 在 Xcode 或 macOS CI 验证。

## 目录职责

- `Sources/YubaiApp`：SwiftUI 界面（延续余白设计语言与 `DS*` 组件体系，详见 [DESIGN.md](../DESIGN.md)），按业务垂直切片：
  - `App/`：入口与根导航（`YubaiApp.swift`）、`State/`、锁屏、同步、备份、每周推送、App Intents 与 UI 测试支持，以及 `Assets.xcassets` / `PrivacyInfo.xcprivacy`。
  - `Features/Home`（账本）、`Features/Entry`（记一笔、拍票据、导入）、`Features/Overview`（全景、存钱、预算、心愿单）、`Features/Ask`（问余白）、`Features/Settings`、`Features/Onboarding`：每个功能自带页面、`*Spec.swift` 与 `*Fixture.swift`。
  - `Shared/`：两个以上功能共用的页面骨架、键盘与弹层容器、输入部件。
  - 功能之间只经 `Destination` 路由与 `AppStore` 协调，不互相调用对方的页面内部实现；只被一个功能用的代码放回那个功能。
- `Sources/YubaiApp/App/State`：App 状态，按块拆成各自 `@Observable` 的对象，`AppStore` 只做组合与协调；规则见 [State/AGENTS.md](../Sources/YubaiApp/App/State/AGENTS.md)。
- `Sources/YubaiDesignSystem`：独立设计系统模块（Apple 平台专用，只依赖 `YubaiCore`）：`Tokens/` 里的 `DSTheme` / `DSMotion` 由 `design-tokens.json` 生成，另有 `DS*` 组件、Remix Icon 路径与修饰符；App 与小组件链接 `YubaiDesignSystem` 产品，hosted 快照测试复用宿主 App 里的那一份。规则见 [YubaiDesignSystem/AGENTS.md](../Sources/YubaiDesignSystem/AGENTS.md)。
- `Sources/YubaiCore`：纯 Swift 业务核心（**schema 4**，兼容 schema 1–3）、独立双池财务计算、导入解析与去重、ChangeSet、助手工具、加密备份与原子存储。持久化不变量与计算边界见 [YubaiCore/AGENTS.md](../Sources/YubaiCore/AGENTS.md)。
- `Sources/YubaiWidgetSupport`：App 与小组件共用的包产品（Apple 平台专用，只依赖 `YubaiCore`）：快照桥 `CaptureSnapshotBridge` 与控件意图 `OpenCaptureControlIntent`（静态库，Xcode 把意图元数据并入链接它的 App 与小组件，不声明 `AppIntentsPackage`；App 启动时向 `CaptureControlRouter` 注册打开方式）。共享代码一律走包产品，生成器不把某个 target 的源文件编进另一个 target。
- `Sources/YubaiWidgets`：iOS 26 锁屏 / 主屏小组件与 ControlWidget，通过 App Group 共享只读快照；App Group 是否启用只看 Info.plist 的 `YubaiAppGroupIdentifier`（`YUBAI_APP_GROUP = NO` 时为空），不靠编译条件。
- `Tests/YubaiCoreTests`：核心计算、迁移、整理、撤销、隐私与备份单测（全合成夹具，`SampleData.swift` 仅属测试目标）。
- `Tests/YubaiAppTests`：macOS SwiftPM App 状态与交互逻辑单测。
- `Tests/YubaiDesignSystemTests` / `Tests/YubaiUITests`：hosted 快照测试与离线 UI 流程测试。
- `Config/App`、`Config/Widgets`：App 与小组件的 `Info.plist` 和 entitlements，放在所有同步文件夹之外，免得被当作资源拷进包。
- `scripts/generate-project.py`：生成 target、编译设置、包产品链接、文件夹同步组骨架与共享 scheme。每个 target 读一个文件夹同步组（`PBXFileSystemSynchronizedRootGroup`），工程里不列任何 Swift 文件；增删、搬动 Swift 文件 `project.pbxproj` 零改动。同步组例外：各文件夹里的 `*.md`（不进包）、`Tests/YubaiDesignSystemTests/__Snapshots__`（参考图从源码目录读）；`Tests/YubaiCoreTests/Fixtures` 整个文件夹拷进测试包，与 `swift test` 一样按 `Fixtures/` 子目录查找。
- `scripts/testflight.sh [ios]`：付费团队配置完成后归档并上传 TestFlight，详见 [TESTFLIGHT.md](TESTFLIGHT.md)。

## 本地构建与测试

### Apple 环境

```sh
python3 scripts/generate-project.py
python3 scripts/ui_consistency.py --self-test
python3 scripts/check_docs.py
python3 -m unittest discover -s scripts/tests
swift test
xcodebuild -project Yubai.xcodeproj -scheme Yubai -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO build
```

UI 测试同时传入 `--test-ledger <UUID>` 与 `YUBAI_UI_TEST_SCRIPT=empty|import|restrain|ask|profile`，只读写缓存目录中的独立账本；导入测试以 `YUBAI_UI_STATEMENT` 的 base64 CSV 注入文件。该入口仅编译进 Debug simulator，设备与 Release 不包含。

正常云端配置位于「设置 → 余白的 AI」，密钥进入 Keychain，开发启动可回退 `DEEPSEEK_API_KEY`（`DEEPSEEK_BASE_URL`、`DEEPSEEK_MODEL` 可覆盖）。测试默认全部离线；实网评测须显式设置 `YUBAI_LIVE_EVAL=1`，见 [台架说明](ai-bench/README.md)。助手工具与外发边界见 [ASSISTANT.md](ASSISTANT.md)。

### Linux Core 构建与测试

Ubuntu 24.04 / Swift 6.2，从仓库根目录运行。若容器无法直连 swift.org，可用 `scripts/install-linux-swift.sh` 从 Docker Hub `swift:6.2-noble` 镜像解压工具链（默认 `/opt/swift-rootfs`，已安装则跳过）：

```sh
scripts/install-linux-swift.sh
export PATH=/opt/swift-rootfs/usr/bin:$PATH
swift build --target YubaiCore
swift test
```

`Package.swift` 在 Linux 自动排除 `YubaiDesignSystem`、`YubaiApp` 与 `YubaiAppTests`。Linux 的 SHA-256、AES-GCM 与 PBKDF2 走仅限 Linux 的 `swift-crypto`，Apple 平台走 CryptoKit / CommonCrypto；两者备份 v1 格式完全兼容。Linux 的 `KeychainAPIKeyStorage` 为进程内存储，iCloud 同步不可用。若受限环境默认缓存只读，可导出 `CLANG_MODULE_CACHE_PATH`、`SWIFTPM_MODULECACHE_OVERRIDE` 与 `XDG_CACHE_HOME` 到 `/tmp`。

## GitHub Actions

仓库公开时标准 Runner 免费；若仓库改为私有，macOS 分钟按 10 倍计费，启用前先问 owner。

- **`Linux Core`**（`.github/workflows/linux-core.yml`，`pull_request` + `workflow_dispatch` 自动运行）：在 `swift:6.2-noble` 容器校验 `generate-project.py` 与 `generate-design-tokens.py --check`、跑 `ui_consistency.py --self-test`、`scripts/tests`、`YubaiCore` 编译与 `swift test`，并独立运行 `check_docs.py` 文档/隐私防漂移门禁。
- **`macOS PR`**（`.github/workflows/macos-pr.yml`，`pull_request` + `workflow_dispatch` 自动快检）：在 `macos-26` 上用 Xcode 26 跑 `swift test --filter YubaiAppTests` 与 `generic/platform=iOS Simulator` 轻量编译，不启动模拟器或跑重型快照。
- **`iOS verify`**（`.github/workflows/ios-verify.yml`，给 PR 打 `ios-verify` 标签或 `workflow_dispatch` 触发）：UI 改版按需全检，启动 iPhone 模拟器运行 `YubaiCoreTests`、`YubaiDesignSystemTests`、`YubaiAppTests` 与 `YubaiUITests` 并导出截图。
- **`Design system acceptance`**（`.github/workflows/design-system.yml`，仅 `workflow_dispatch` 手动触发）：20 张明暗快照校验与动效视频录制，不阻塞常规 PR。

## 本机签名、App Group 与版本

- 应用 Debug / Release 使用 [Config/iCloud.xcconfig](../Config/iCloud.xcconfig)，Widget 使用 [Config/Widgets.xcconfig](../Config/Widgets.xcconfig)；两者先包含 [Config/AppGroup.xcconfig](../Config/AppGroup.xcconfig) 的共享默认（`YUBAI_ICLOUD = NO`、`YUBAI_APP_GROUP = YES`），再经 [Config/Signing.xcconfig](../Config/Signing.xcconfig) 可选包含已忽略的 `Config/Local.xcconfig`。
- 测试 target 仅包含 `Config/Signing.xcconfig`，不继承应用 entitlement 或编译条件。
- 免费 Apple ID 的 Personal Team 支持 App Groups（[Apple 官方 iOS 能力表](https://developer.apple.com/help/account/reference/supported-capabilities-ios)）：在 Xcode 为 `Yubai` 与 `YubaiWidgets` 选同一 Personal Team 并保持自动签名即可关联 `group.app.yubai.personal`。若签名注册失败，在 `Config/Local.xcconfig` 写 `YUBAI_APP_GROUP = NO` 后重新构建，小组件自动回退为纯入口按钮。
- 严禁把个人 `DEVELOPMENT_TEAM`、证书或签名材料写进工程、生成器或模板；需要本机覆盖时从 [Config/Local.xcconfig.example](../Config/Local.xcconfig.example) 复制。
- 日常 `MARKETING_VERSION = 2.0.0`、`CURRENT_PROJECT_VERSION = 1`；`scripts/testflight.sh` 仅在归档副本命令行以 UTC `YYYYMMDDHHMM` 覆盖 build number 并重建无 alpha 的 RGB iOS 图标。

## 可选 iCloud 账本

启用 iCloud 仅修改本机忽略的 `Config/Local.xcconfig`，不改共享默认值：

```xcconfig
YUBAI_ICLOUD = YES
```

四组 iOS entitlement 由 xcconfig 自动选择（完整矩阵见 [TESTFLIGHT.md](TESTFLIGHT.md#加密和隐私)）。需付费 Apple Developer Team 为 `app.yubai.personal` 开启 iCloud Documents 并关联 `iCloud.app.yubai.personal` 容器。

安装后默认「仅本机」，在「设置 → iCloud 同步 / 备份与恢复」主动切换。容器探测在后台进行；自定义数据目录与 UI 测试目录不连接 iCloud。每次修改先原子写本机、写 `.icloud-pending` 标记再后台上传；远端冲突与版本切换均先把未选中版本写入恢复历史，再应用选定版本。设备解锁设置留在本机，iCloud 账本中固定为关闭。

## 存储、恢复与存储空间

核心持久化不变量（**schema 4**、附件外置 `Attachments/<UUID>`、Recovery **4 MiB / 8 份**与 10 分钟锚定合并、备份 v1 加密参数、云端禁用 `URLCache`）集中在 [Sources/YubaiCore/AGENTS.md](../Sources/YubaiCore/AGENTS.md)。

- 「设置 → 备份与恢复 → 存储空间」通过 `LedgerRepository.storageUsage()` 统计账本、`Attachments` 与 `Recovery` 实际磁盘占用（十进制 KB / MB / GB）。
- 旧截图清理（`StorageAttachments`）仅删除账目引用且非导入原件的旧截图并保留恢复版本；`clearRecoveryHistory` 与 `eraseAllLocalData` 均先建私有回滚快照，`eraseAllLocalData` 只清本机目录且不删 Keychain 密钥。
- `LedgerSyncTests`、`StoragePolicyTests`、`StorageManagementTests`、`StorageCacheTests` 离线覆盖附件迁移、恢复预算、并发冲突与清理回滚。
