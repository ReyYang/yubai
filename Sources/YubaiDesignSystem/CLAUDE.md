# YubaiDesignSystem

余白的设计系统模块。Apple 平台专用（Linux 不编译），只依赖 YubaiCore。App 和小组件链接 `YubaiDesignSystem` 产品；hosted 快照测试用宿主 App 里的那一份，不再单独链接。

## 放什么

- `Tokens/`：`DSTheme.swift`、`DSMotion.swift`（生成物），`DSInteraction`、`DSLayout`，以及旧一代的 `Yubai*` token。
- `Specs/`：组件用到的画布数字（`HomeSpec` 等）。页面独有的数字留在 `Sources/YubaiApp/<名字>Spec.swift`，写成同名 enum 的 extension。
- `Modifiers/`、`Surfaces/`、`Styles/`、`Layouts/`、`Gestures/`、`Input/`、`Icons/`、`Environment/`：修饰符、纸面与浮层、按钮样式、布局、手势、文字输入、图标、环境键。
- `Components/`：通用组件，一个文件一个主类型，文件名就是类型名。
- `Testing/DSUITestHooks.swift`：UI 测试的启动状态和探针，由 App 启动时装好（`UITestSupport.installDesignSystemHooks()`）。模块自己不读启动参数；唯一例外是 `Diagnostics/OverviewRenderCounts.swift` 读 `-YubaiLogOverviewRenderCounts`（只打日志，不改行为）。

## 不放什么

- 不 import 功能代码，不依赖 `AppStore`、`Destination`、`UITestSupport` 或任何页面。要读这些的组件留在 `Sources/YubaiApp`，按功能命名（例如 `Page.swift`、`SurfacePresentations.swift`、`MoneyInputRow.swift`）。
- 不放页面、fixture、业务规则。

## 规则

- token 只由 `python3 scripts/generate-design-tokens.py` 从 `design-tokens.json` 生成，不手改 `Tokens/DSTheme.swift` / `Tokens/DSMotion.swift`；改完跑 `--check`。生成的 token 全部 public。
- 只把 App、小组件或测试真正用到的类型和成员标成 public；App 构造的 struct 写显式的 `public init`。其余保持 internal 或 private。
- 每个文件尽量不超过 400 行（生成物除外）。
- 新文件放进对应子目录即可，SwiftPM 自动收进模块，不用改 Xcode 工程。
- 改外观先改设计稿；验收跑 `YubaiDesignSystemTests` 快照和 `python3 scripts/ui_consistency.py --self-test`。用法和 CSS 对照见 `.claude/skills/design-system/SKILL.md`。
