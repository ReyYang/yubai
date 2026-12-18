# 余白 · Agent 入口地图

余白是本地优先的 iPhone 个人财务管家（`YubaiCore` 纯 Swift 核心可在 Linux 编译测试）。本文件是唯一全局入口；具体细则下沉至各文档与模块级 `AGENTS.md`，不重复抄写。

## 核心边界（只锁底线，其余交给工程判断与 CI）

1. **平台与运行环境**：仅做 **iPhone（最低 iOS 26）**，Xcode 26 / 包级 Swift 5 语言模式（`YubaiCore` 单目标 Swift 6）；`Package.swift` 声明 macOS 仅用于跑 `swift test`（`YubaiAppTests`），无 Mac 版。默认免费 Personal Team 配置（`YUBAI_ICLOUD = NO`、`YUBAI_APP_GROUP = YES`）。
2. **公开仓零隐私**：不向仓库提交个人签名配置、账号/设备信息、密钥或私有服务链接（如 OpenArtifacts 地址，统一放 Linear）；细项由静态门禁自动校验。
3. **风格延续与分级评审**：延续余白现有视觉语言、`DS*` 与 Remix Icon，不无故推翻为系统默认外观；遇到原生控件体验明显更优时，鼓励主动提出并按需采用。**新页面或较大交互改版**先在 OpenArtifacts 出原型经 owner 确认再写代码；已有设计定稿、局部微调、排障及纯数据/工程改动直接写代码。
4. **录入的信息要看得见**：用户录入的每条信息都要在他会找它的地方出现，且显示录入的最细一层（用途 > 小类 > 大类，账单名字统一用 `Entry.specificName`）。字段与显示位置的封闭清单见 [docs/FIELD-DISPLAY.md](docs/FIELD-DISPLAY.md)；加字段必须同时在表里写明「显示在哪」或「为什么不显示」，`FieldDisplayMatrixTests` 会拦。
5. **唯一真源与干净交付**：业务逻辑与算式以 `YubaiCore` 源码及测试为唯一真源；任务结束保持工作区干净（不留临时产物或独立验证文档），在 PR 描述中写清改动范围与验证结果。

## 目录与文档路由

| 目标 | 入口 |
|---|---|
| 视觉品味、Token/图标/动效、键盘承载、无障碍底线与评审流程 | [DESIGN.md](DESIGN.md) |
| 现行界面统一词汇表与禁止旧词 | [CONTEXT.md](CONTEXT.md) |
| 每个录入字段在哪些页面显示（字段 × 页面表） | [docs/FIELD-DISPLAY.md](docs/FIELD-DISPLAY.md) |
| `YubaiCore` 持久化不变量、Schema 4 与核心计算边界 | [Sources/YubaiCore/AGENTS.md](Sources/YubaiCore/AGENTS.md) |
| `YubaiApp/State` 状态分域与 `AppStore` 协调规则 | [Sources/YubaiApp/App/State/AGENTS.md](Sources/YubaiApp/App/State/AGENTS.md) |
| `YubaiDesignSystem` Token、组件与动效角色速查及模块边界 | [Sources/YubaiDesignSystem/AGENTS.md](Sources/YubaiDesignSystem/AGENTS.md) |
| 本地构建、签名、iCloud、存储与 CI 说明 | [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) |
| 助手工具、长期记忆、外发脱敏与隐私边界 | [docs/ASSISTANT.md](docs/ASSISTANT.md) |
| Token 生成管线与手动快照工作流 | [docs/design-tokens.md](docs/design-tokens.md) |
| 免费真机安装 / 付费后 TestFlight 流程 | [docs/INSTALL-iPhone.md](docs/INSTALL-iPhone.md) · [docs/TESTFLIGHT.md](docs/TESTFLIGHT.md) |

## 官方 Skill（按需读取）

仓库 `.claude/skills/`（Codex 经 `.agents/skills` 读同一目录）仅保留 2 个 Apple 官方核心 Skill：

- `swiftui-specialist`：编写或评审 SwiftUI 状态、性能、列表标识、动画与本地化时读取。
- `app-intents-specialist`：改动 Siri / 快捷指令 / 小组件配置与 App Intents 时读取。

## 验证命令与分层 CI 门禁

```sh
swift test                                        # Linux 跑 YubaiCoreTests；macOS 含 YubaiAppTests
python3 scripts/ui_consistency.py --self-test     # 列表行弹层防崩溃、精准裸色/.cornerRadius、旧词、防泄密与 Token 同步
python3 scripts/check_docs.py                     # 文档断链、行数门禁、隐私与 Package.swift 排除检查
python3 -m unittest discover -s scripts/tests     # 脚本与工程生成器单测
```

- Xcode 工程用文件夹同步组，增删或搬动 Swift 文件不用改 `Yubai.xcodeproj`；只有改 target、编译设置或同步组例外时才运行 `python3 scripts/generate-project.py` 并提交结果；修改 `design-tokens.json` 后运行 `python3 scripts/generate-design-tokens.py`；在模块目录增删 `.md` 时同步更新 `Package.swift` 的 `exclude` 列表并重跑生成器（同步组把 `.md` 排除出包）。
- **从遗漏里长规则，不长测试**：owner 指出的遗漏，修好后把它归到一条原则（写进本文件或对应文档）；一条原则只配一个测试，不按 bug 逐个加；新原则能覆盖旧测试时删掉旧测试。
- **分层 CI（公开仓免费；若改私有仓先问 owner）**：
  - **常规 PR 自动快检**：`Linux Core`（工程一致性 + 静态与文档门禁 + `YubaiCore` 单测）与 `macOS PR`（`YubaiAppTests` + iOS Simulator 轻量编译）随 `pull_request` 自动运行。
  - **UI 改版按需全检**：给 PR 打 `ios-verify` 标签触发 `.github/workflows/ios-verify.yml`（全套单测 + `YubaiUITests` + 导出截图）；重型快照/录屏 `.github/workflows/design-system.yml` 保持手动触发。
