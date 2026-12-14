<div align="center">

<img src="docs/brand-kit/vector/yubai-lockup-horizontal.svg" alt="余白 Yubai" width="420">

### 花之前，告诉你还能不能花。

一个住在 iPhone 里的财务管家。账本留在本机，不用注册；<br>
AI 负责理解和整理，数字永远由代码来算。

![iOS 26+](https://img.shields.io/badge/iOS-26%2B-2f6f5e)
![Swift](https://img.shields.io/badge/Swift-6.2%20toolchain%20·%20v5%20mode-f05138)
![SwiftUI](https://img.shields.io/badge/UI-SwiftUI-0a84ff)
![Local first](https://img.shields.io/badge/data-local--first-6b5b3e)
![License](https://img.shields.io/badge/license-Apache--2.0-blue)

</div>

---

## 为什么是余白

大多数记账 App 是一张换了皮的 Excel：你填格子，它画饼图，判断还是得自己做。

余白想做的是**管家**，不是表格。它看着你的账户、固定收支和下一次发薪日，在你掏钱之前算清楚「还能花多少」；它记得你写下的消费观，在你犹豫要不要买的时候，按你自己的标准帮你想一想。

同时它首先是一个好用的记账 App：手动记一笔、改一笔永远是最快的路，和 AI 说话只是多一条路。

> 余白 2.0 · 管家 —— AI 做事，代码算数。

## 核心体验

| | |
|---|---|
| **还能花** | 当前周期里，扣除信用欠款、存着、本月先攒和还要付的固定收支后还能花的钱。点开金额能追溯每一项，数字由本机计算。 |
| **该不该买** | 想买一样东西时问余白。它用本机算出的数字，对照你的消费观，给出买、等等或算了的建议，并说清依据。 |
| **心愿单** | 还在想的东西先放进来。买了一个月后，余白会问一句「用得怎么样？」，你的回答会慢慢让判断更准。 |
| **每周来信** | 每周一份回顾：上周的数字与变化，以及余白这周对你多了解的一点。 |
| **消费观** | 写下原则、想克制的、愿意多花的。余白从聊天里记下的生活背景也在「余白记得的」里，随时可看、可改、可删。 |

### 其他你会用到的

- **双标签 + 居中记一笔**：底栏为 `首页 · 全景`，居中「记一笔」（长按打开「常用」）；首页内置「问余白」入口，右上角进入「设置」。
- **记一笔 / 改一笔**：两位小数人民币金额、大类与小项、用途、支出 / 收入 / 转账；最近删掉的记录可撤销。
- **固定收支**：房租、订阅、分期、工资都按期出现在月历与清单中，每期确认已付或关联已有账目。
- **全景与复盘**：按周期查看资产、收支复盘、分类预算与存钱进度，并追溯到原始账目。
- **快速记账**：锁屏 / 主屏小组件、控制中心按钮和快捷指令；截图或一句话也能补记。
- **导入账单**：支持 CSV、TSV、XLSX。先按「对方」把重复往来归组，再交给云端整理，问题集中一次回答；可后台继续，可整批撤销。
- **对余额与整理**：多账户对余额、按商户整理 / 逐笔整理剩余未分类记录。
- **备份与恢复**：密码加密的完整备份与 CSV 导出；本机自动保留最近 8 份恢复版本；可选 iCloud 同步（需付费开发者账号）。

## 隐私与 AI 边界

余白默认**完全离线**。云端智能（DeepSeek）需要你在「设置 → 余白的 AI」里自己填入密钥后才会开启。

- **数字只来自本机。** 金额、余额、还能花都由 `YubaiCore` 计算，AI 只能通过只读工具查询，不能改已有记录的金额。
- **修改需要你确认。** AI 想改账本时，会以「余白的建议」的形式提出，由你点头。
- **外发内容最小化。** 只发送任务需要的脱敏摘要（日期、金额、商户等）；原始图片、账单文件、交易单号不会离开手机。「发给云端的内容」页面可以查看最近每一次发送。
- **密钥只在 Keychain。** 不进入账本，也不进入备份。

完整的外发边界见 [docs/ASSISTANT.md](docs/ASSISTANT.md)。

## 技术栈

| 层 | 说明 |
|---|---|
| `Sources/YubaiApp` | SwiftUI App，只做 iPhone。最低 iOS 26；延续余白现有视觉语言与 `DS*` 组件体系，原生控件体验明显更优时按需采用。 |
| `Sources/YubaiDesignSystem` | 独立设计系统模块：由 `design-tokens.json` 生成的语义色板 / 弹簧动效、Remix Icon 4.9.1 路径、修饰符与通用 `DS*` 组件，App 与小组件共用。 |
| `Sources/YubaiCore` | 纯 Swift 业务核心（schema 4）：账本模型与迁移、独立双池财务计算、导入解析与去重、整理与助手工具、加密备份、原子存储与恢复版本。**不依赖 UI，可在 Linux 上编译和测试。** |
| `Sources/YubaiWidgetSupport` | App 与小组件共用的快照桥与控制中心按钮意图（包产品）。 |
| `Sources/YubaiWidgets` | 小组件与控制中心按钮，通过 App Group 共享快照。 |
| `Sources/CArchive` | 读取 XLSX 用的极小 C 解压层。 |
| 云端智能 | DeepSeek Chat API（默认 `deepseek-flash` / `deepseek-v4-pro`），无联网搜索。 |
| 依赖 | 只有 [swift-crypto](https://github.com/apple/swift-crypto)，且仅在 Linux 上使用；Apple 平台走 CryptoKit / CommonCrypto。 |

```text
Sources/
├── YubaiApp/           SwiftUI 界面：App/（入口、State、App Intents）、Features/<功能>/、Shared/
├── YubaiDesignSystem/  独立设计系统（Token、动效、Remix Icon、DS* 组件）
├── YubaiCore/          纯 Swift 业务核心（含 Assistant/ 助手与整理）
├── YubaiWidgetSupport/ App 与小组件共用的快照桥和控件意图
├── YubaiWidgets/       小组件与控制中心按钮
└── CArchive/           XLSX 解压
Tests/
├── YubaiCoreTests/          纯 Swift 单元测试（全合成夹具）
├── YubaiAppTests/           macOS SwiftPM App 逻辑单测
├── YubaiDesignSystemTests/  hosted 快照测试
└── YubaiUITests/            离线 UI 流程测试
```

## 本地构建

### 环境

- macOS + Xcode 26（Apple SDK），包级 Swift 5 语言模式（`YubaiCore` 为 Swift 6）
- 免费 Apple ID 的 **Personal Team** 就够用，不需要付费开发者账号

### 在 iPhone / 模拟器上运行

1. 打开 `Yubai.xcodeproj`，scheme 选 **Yubai**。
2. 在 **Yubai** 和 **YubaiWidgets** 两个 target 的 *Signing & Capabilities* 里选同一个 Personal Team，保持自动签名。
3. （可选）需要本机覆盖配置时：

   ```sh
   cp Config/Local.xcconfig.example Config/Local.xcconfig   # 已被 git 忽略
   ```

   - `YUBAI_ICLOUD = NO`：免费团队保持关闭。
   - `YUBAI_APP_GROUP = YES`：App Group 默认开启；如果签名注册失败，设 `YUBAI_APP_GROUP = NO`，小组件会退回为纯入口按钮。

4. 选择设备，Run。真机日常使用请装 **Release** 构建，Debug 会慢很多。

命令行编译（Apple Silicon 上务必带上架构参数，否则小组件的 x86_64 链接会失败）：

```sh
xcodebuild -project Yubai.xcodeproj -scheme Yubai -configuration Release \
  -destination 'generic/platform=iOS Simulator' \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO build
```

> 免费 Personal Team 的签名大约 7 天过期，到期重新构建安装即可。**不要为了续签先卸载**，卸载会删除本机账本；更新前先在「设置 → 备份与恢复」导出一份加密备份。

更完整的真机步骤见 [docs/INSTALL-iPhone.md](docs/INSTALL-iPhone.md)。

### 在 Linux 上测试 Core

`YubaiCore` 不依赖 SwiftUI，可以在任何 Linux 机器或容器里免费跑完整的单元测试：

```sh
scripts/install-linux-swift.sh             # 取出 Swift 6.2 工具链到 /opt/swift-rootfs（已装则跳过）
export PATH=/opt/swift-rootfs/usr/bin:$PATH
swift test
```

包清单在 Linux 上会自动排除 App 与设计系统目标。默认测试全部离线；需要连真实 DeepSeek 的评测必须显式设置 `YUBAI_LIVE_EVAL=1`，见 [docs/ai-bench/README.md](docs/ai-bench/README.md)。

### 关于 CI

本仓库为公开仓，标准 GitHub Actions Runner 免费：

- **常规 PR 自动快检**：`Linux Core`（工程一致性 + 静态与文档门禁 + `YubaiCore` 编译与单测）与 `macOS PR`（`YubaiAppTests` + iOS Simulator 轻量编译）随 `pull_request` 自动触发。
- **UI 改版按需全检**：给 PR 打 `ios-verify` 标签触发 `iOS verify`（全套单测 + `YubaiUITests` + 导出截图）。
- **重型视觉验收**：`Design system acceptance`（20 张明暗快照 + 动效录屏）保持手动 `workflow_dispatch` 触发，不阻塞常规 PR。

## 文档

| 文档 | 内容 |
|---|---|
| [AGENTS.md](AGENTS.md) | Agent 入口地图、核心边界、路由与分层 CI 门禁 |
| [DESIGN.md](DESIGN.md) | 视觉品味、八原则、键盘承载、Token/图标/动效、无障碍底线与 OpenArtifacts 评审流程 |
| [CONTEXT.md](CONTEXT.md) | 当前领域口径、现行界面统一词汇表与禁止旧词 |
| [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) | 开发说明：目录职责、签名配置、iCloud、存储与分层 CI |
| [docs/ASSISTANT.md](docs/ASSISTANT.md) | 助手工具、长期记忆与隐私外发边界 |
| [docs/design-tokens.md](docs/design-tokens.md) | Token 生成管线与手动快照工作流 |
| [docs/INSTALL-iPhone.md](docs/INSTALL-iPhone.md) | 免费团队真机安装 |
| [docs/TESTFLIGHT.md](docs/TESTFLIGHT.md) | 将来有付费账号后的 TestFlight 流程 |

## 参与

余白目前由作者一个人自用打磨。欢迎提 Issue 讨论想法或报告问题。贡献代码前请先看两条约定：

- **风格延续与分级评审。** 延续既有视觉语言与 `DS*` 组件体系；新页面或较大交互改版先在 OpenArtifacts 评审原型，详见 [DESIGN.md](DESIGN.md)。
- **界面克制少字。** 让版式、层级、数字与控件自己说话，不加解释性副标题，详见 [DESIGN.md](DESIGN.md)。

## 许可证

[Apache License 2.0](LICENSE) © 2026 ReyYang
