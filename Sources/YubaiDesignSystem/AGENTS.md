# YubaiDesignSystem

余白的独立设计系统模块（Apple 平台专用，Linux 不编译，只依赖 `YubaiCore`）。App 与小组件链接本模块，hosted 快照测试复用宿主 App 内那一份。延续现有 `DS*` 组件与 Remix Icon 体系，新代码统一用 `DS.*`，不再新增旧一代 `Yubai*` 样式。

## 目录与边界

- `Tokens/`：`DSTheme.swift`、`DSMotion.swift`（由 `design-tokens.json` 生成，不手改）、`DSInteraction`、`DSLayout`（整数数量常量，不把几何 token 强转 `Int`）及存量 `Yubai*` 。
- `Specs/`：共享部件数字规格；页面独有规格留 `Sources/YubaiApp/Features/<功能>/<名称>Spec.swift`。
- `Components/`、`Modifiers/`、`Surfaces/`、`Styles/`、`Layouts/`、`Gestures/`、`Input/`、`Icons/`、`Environment/`：通用组件与修饰符，命名与主类型保持一致。
- `Testing/`：`DSUITestHooks.swift` 由 App 启动注入，模块不直接读启动参数（仅 `Diagnostics/OverviewRenderCounts.swift` 例外）。
- **依赖方向**：不 import 业务页面、`AppStore`、`Destination`、`UITestSupport`，不放 fixture 与业务规则；仅将 App / 小组件 / 测试必需的类型与 `init` 标 `public`。

## Token、组件与修饰符速查

- **Token 映射**：保持 JSON 顺序转 lowerCamel，如 `color.ink-2` → `DS.Color.ink2`、`typography.styles.n-spine-lg` → `DS.Font.nSpineLg`、`spacing.space-12` → `DS.Space.s12`、`radius.radius-pill` → `DS.Shape.pill`、`icon.glyphs.cat-food` → `DS.Icon.catFood`（用 `DSIconView` 绘制）。改完 JSON 运行 `python3 scripts/generate-design-tokens.py` 并通过 `--check`。
- **常用组件地图**（具体签名以 `Components/<TypeName>.swift` 为唯一真源）：
  - 列表与预算：`DSListRow`（AX1 起两行）、`DSInlineTag`、`DSDayHeader`、`DSBudgetRow`、`DSAmberTile`、`DSHero`、`DSDonut`、`DSSubCalendar`
  - 交互与导航：`DSTabBar`、`DSAskBar`、`DSSearchField`、`DSAccordion`、`DSCategoryPicker`、`DSSegmented`、`DSSwitch`、`DSButton`、`DSAlertCard`
  - 浮层与输入：`DSFloatingCard`、`DSFloatingMenu`、`DSSheet`、`DSRowField`、`DSKeypad`
- **常用修饰符与防坑**：`.dsSurface`、`.dsCard`、`.dsPill`、`.dsText`、`.dsShadow`、`.dsFillWidth`、`.dsPressStyle`、`.dsRowEnter`、`.dsBreathe`、`.dsShimmer`、`.dsSheet`。
  - 圆角统一用 `.clipShape(.rect(..., style: .continuous))` 替代已废弃的 `.cornerRadius()`；外投影放在 `clipShape` 之后以免被裁切。
  - 禁止在 `ForEach` / 列表行内挂 `.sheet`/`.alert`/`.dsSheet`（防止 SwiftUI 动态行状态丢失与崩溃，须提升到稳定外层容器）。

## 动效角色与触感速查

定制动效经 `DSMotion.animation(.role, reduceMotion:, property:)`（读 `@Environment(\.dsReduceMotion)`；状态位移用 `.movement`，视图淡入淡出挂在 `.transition` 用 `.opacity`）：

| 弹簧 | 适用 `DSMotion.Role` |
|---|---|
| `snappy`（1 · 300 · 22） | `.press`、`.control`、`.chevronRotate`、`.menu` |
| `smooth`（1 · 200 · 28） | `.layout`、`.scroll`、`.progress`、`.rowEnter`、`.dismiss`、`.entrySheet` |
| `standard`（1 · 130 · 14） | `.pressDim`、`.accordion`、`.stateChange`、`.number`、`.barGrow` |
| `bouncy`（1 · 180 · 12） | `.popIn`、`.floatCard` |
| `system` | `.sheet`（原生 `.sheet` 用系统弹簧） |

- 拖拽跟手通过 `SpringFlight` 采样 `DSMotion.smooth`；循环动效用 `PhaseAnimator`/`KeyframeAnimator`（减弱动态时停住）。
- 触感：`DSMotion.Haptic.save`（success）、`.overspend`（warning）、`.toggle`（selection）、`DSMotion.Press.haptic`（light impact）。

## 验证

```sh
python3 scripts/generate-design-tokens.py --check
python3 scripts/ui_consistency.py --self-test
```

完整 token 管线、Gallery（`-YubaiDesignSystemGallery`）与手动快照工作流见 [docs/design-tokens.md](../../docs/design-tokens.md)。
