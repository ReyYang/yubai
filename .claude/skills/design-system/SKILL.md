---
name: design-system
description: Use when writing or changing any SwiftUI screen in Yubai; apply the generated tokens, shared components, spring motion, and acceptance checks.
---

# 余白 SwiftUI 设计系统

先读仓库 `AGENTS.md` 和 `CONTEXT.md`。设计变更先进入设计系统与设计稿，经 owner 确认后再写代码；本技能不授权发布、触发工作流或更改 OpenArtifacts 设计页。界面可见文字限标题、数字和事实、控件、状态；不在代码中补说明句。交付列出新增或改动的可见中文字符串。

## 真源与生成

`design-tokens.json` 是唯一 token 真源。运行：

```bash
python3 scripts/generate-design-tokens.py
python3 scripts/generate-design-tokens.py --check
```

不要手改 `DSTheme.swift` / `DSMotion.swift`。OpenArtifacts 原生设计系统「余白 · Yubai Design System」（`tokens.json` / `tokens.css`）也应与同一份 JSON 对齐；不要从设计页 CSS 反写 token。设计系统是独立模块 `Sources/YubaiDesignSystem`（生成的 token 在 `Tokens/`，组件在 `Components/<类型名>.swift`，规则见该目录的 CLAUDE.md），由 SwiftPM 编译，加文件不用改工程；App 用到的类型和成员要写 public。页面位于 `Sources/YubaiApp`，工程只 glob 该目录第一层；增加 App 的 Swift 文件后运行 `python3 scripts/generate-project.py`，不手改 pbxproj。

命名保持 JSON 顺序，去掉连字符并转 lowerCamel：

| JSON | Swift |
|---|---|
| `color.ink-2` / `accent-soft` | `DS.Color.ink2` / `.accentSoft` |
| `typography.styles.n-spine-lg` | `DS.Font.nSpineLg`，类型 `DS.TextStyle` |
| `spacing.space-12` | `DS.Space.s12` |
| `radius.radius-xs/s/m/sheet/float` | `DS.Radius.xs/s/m/sheet/float` |
| `radius.radius-pill` | `DS.Shape.pill`，`DS.Radius.isPill`，不转换成大半径 |
| `stroke.hairline` / `size.row-bill-2` | `DS.Stroke.hairline` / `DS.Size.rowBill2` |
| `size.segmented-inset` | `DS.Size.segmentedInset`（3） |
| `size.bar-calm/amber/mini` | `DS.Size.barCalm/barAmber/barMini`（4/6/3） |
| `size.day-bar-gap/day-bars-h` | `DS.Size.dayBarGap/dayBarsH`（3/36） |
| `size.donut/donut-stroke` | `DS.Size.donut/donutStroke`（136/18） |
| `size.legend-swatch/brand-tile/menu-w` | `DS.Size.legendSwatch/brandTile/menuW`（10/18/208） |
| `shadow.shadow-float/near/key` | `DS.Shadow.float/near/key`，仅 color/radius/x/y |
| `icon.glyphs.cat-food` | `DS.Icon.catFood`，用 `DSIconView(icon:size:color:)` 画 |
| `motion.springs.smooth` | `DSMotion.smooth`、`.smoothToken`、`.smoothAnimation` |

颜色自动适配 light/dark，包含 sRGB alpha；带 `contrast` 的颜色（`ink-3`、`chevron`、`separator`）在系统「增强对比度」打开时换成对应值；不要再通过 `.opacity` 还原 `icon-quiet` 的 alpha。SF 数字使用 rounded + monospacedDigit；`dsText` 根据 relativeTo 缩放字号、tracking 和行盒。iOS 用 `@ScaledMetric`，macOS 保留基础字号；行盒只补 token 行高相对原生字体行高缺少的 leading，不重复加系统已有的 leading。

Never derive a size by arithmetic on unrelated tokens — add a token to `design-tokens.json` instead.

图例色块用 `DS.Size.legendSwatch`，订阅日历品牌小方块用 `DS.Size.brandTile`；两者圆角用 `DS.Radius.xs`（4）。`DSInteraction` 只保留 `reducedPressOpacity`、`warningFraction`、`holdDuration` 和 `floatScale`，不存派生几何。

数量不是几何；在 `Tokens/DSLayout.swift` 的 `DSLayout` 定义整数，不把 `DS.*` 或 `DSInteraction.*` 转成 `Int`：

```swift
enum DSLayout {
    static let keypadColumns = 4
    static let categoryRow = 5
    static let heroBudgets = 3
    static let weekdays = 7
}
```

Gallery 的柱高和金额是 fixture 数据；柱高在 `private enum GallerySample` 中写普通 `[CGFloat]` 数值数组，金额直接写样例数值，不从 token 凑数。展示标签用现有 token 或 `.fixedSize()`。

所有 Swift 文件都检查 token 转数量和不相关 token 算术：跨 token family 的运算，以及包含两个以上几何 token 引用的乘除式都被拒绝。完整表达式只允许以下已记录的布局关系：同心内圆角 `DS.Radius.<x> - DS.Size.segmentedInset`；分隔线缩进 `DS.Size.icon + DS.Space.s12` 和 `DS.Space.s12 + DS.Size.iconTile + DS.Space.s12`。这些例外不能再拼乘除式来派生尺寸。

## 组件调用

以下是常用组件的签名摘要，参数以 `Components/` 里的源码为准（2026-11-30 逐个核对过）；数据类型均为组件旁的 struct 或嵌套类型。默认闭包为空，业务由调用者提供。

```swift
DSListRow(icon: DS.Icon?, name: String, amount: String, detail: String? = nil,
          tag: DSInlineTag? = nil, separator: Bool = true,
          amountColor: Color = DS.Color.ink, inline: DSListRow.Inline? = nil) // AX1 起两行
DSInlineTag(title: String, tone: DSInlineTag.Tone = .warning) // .warning / .positive
DSDayHeader(title: String, total: String, today: Bool = false, first: Bool = true)
DSBudget(id: String, name: String, total: String, remaining: String, usedFraction: Double,
         overspent: Bool = false)
DSBudgetRow(budget: DSBudget) // usedFraction ≥ 0.85 时显示 AmberTile
DSAmberTile(budget: DSBudget)
DSAccordion(items: [DSAccordion.Item], expandedID: Binding<String?>,
            onSelect: (String, String) -> Void = { _, _ in }, onAdd: (String) -> Void = { _ in })
DSHero(amount: String, daily: String, remainingDays: Int, days: [DSHero.Day],
       budgets: [DSBudget], onAmount: () -> Void = {}, title: String = "还能花",
       tint: Color = DS.Color.ink, titleTint: Color = DS.Color.ink3,
       guide: CGFloat? = HomeSpec.barGuide, onBudget: (() -> Void)? = nil)
DSTabBar(selection: Binding<DSTabBar.Tab>, onEntry: () -> Void, onEntryHold: () -> Void = {})
DSAskBar(onAsk: () -> Void = {})
DSSearchField(title: String, text: Binding<String>, identifier: String? = nil)
DSCategoryPicker(categories: [DSCategoryPicker.Category], subcategories: [String],
                 selectedID: Binding<String>, selectedSubcategory: Binding<String?>,
                 onAll: () -> Void = {}, onAdd: () -> Void = {})
DSFloatingMenu(onEdit: () -> Void = {}, onRecategorize: () -> Void = {},
               onDuplicate: () -> Void = {}, onDelete: () -> Void = {},
               recategorizationEnabled: Bool = true)
DSFloatingCard(name: String, amount: String, impact: String, metadata: String,
               note: String? = nil, warning: String? = nil, showsMenu: Bool = false,
               onMore: () -> Void = {}, onDone: () -> Void = {}, onEdit: () -> Void = {},
               onRecategorize: () -> Void = {}, onDuplicate: () -> Void = {}, onDelete: () -> Void = {},
               amountColor: Color = DS.Color.ink, effectValue: String = "", effectTail: String = "",
               route: (DSFloatingCard.Route, DSFloatingCard.Route)? = nil, recovery: AnyView? = nil,
               recategorizationEnabled: Bool = true)
DSSheet(title: String) { Content() }
DSSegmented(choices: [(Value, String)], selection: Binding<Value>, width: CGFloat? = HomeSpec.segmentedWidth,
            identifier: ((Value) -> String)? = nil, compact: Bool = false) // 填满一行传 width: nil
DSSegmented(options: [String], selection: Binding<String>, width:, identifierPrefix:, compact:) // 值就是标签
DSButton(_ title: String, kind: DSButton.Kind = .primary, enabled: Bool = true,
         action: @escaping () -> Void) // .primary / .secondary / .text
DSAlertCard(title: String, detail: String = "", value: String = "", tone: DSAlertCard.Tone = .warning,
            subtitle: String? = nil, onTap: () -> Void = {}) // .warning / .positive
DSDonut(slices: [DSDonut.Slice], identifierPrefix: String = "overviewCategory_", onSelect: (String) -> Void = { _ in })
DSSubCalendar(days: [DSSubCalendar.Day], leadingEmptyDays: Int = 0, onSelect: (Int) -> Void = { _ in })
DSSwitch(title: String, isOn: Binding<Bool>, showsTitle: Bool = true)
```

记一笔胶囊只有一份实现：App 层 `EntrySheetView.swift` 的 `EntryPill` / `EntryFlagPill`，gallery 直接展示它们。分段在辅助功能字号下、有标签超过 3 个字时竖排换行，不缩字。`DSAccordion.Item(id:icon:title:subitems:)`；`expandedID` 只存一个 ID。`DSHero.Day(id:height:state:)` 的 state 为 `.past/.warning/.today/.future`。`DSCategoryPicker.Category(id:name:icon:suggested:)` 最后一项是「全部」。`DSDonut.Slice(id:name:value:amount:)` 按 value 降序，全景取前五类，其余并成一组「其他」。`DSSubCalendar.Day(number:brand:color:)` 的品牌色是调用者数据，不进入通用 palette。

`DSFloatingCard` 自带 scrim，放在稳定页面的 ZStack 上层。菜单最后一项为「删除」，由业务接确认与删除逻辑。Sheet 必须通过稳定页面的 `.dsSheet(isPresented:content:)` 呈现，内部放 `DSSheet`；原生 presentation 管理弹簧、拖动与 grabber，不把 presenter 放进 ForEach/列表行。内容测量决定 detent，不写固定空白高度。

## 修饰器

```swift
.dsSurface(_ color: Color, radius: CGFloat, padding: EdgeInsets? = nil)
.dsCard() // raised + radius-m + space-16
.dsPill(_ color: Color = DS.Color.surface, padding: EdgeInsets? = nil)
.dsText(_ style: DS.TextStyle)
.dsShadow(_ shadow: DS.Shadow)
.dsFillWidth() // maxWidth infinity, leading
.dsPressStyle() // 或 .buttonStyle(DSPressStyle())
.dsRowEnter(index: Int)
.dsBreathe()
.dsShimmer()
.dsSheet(isPresented: Binding<Bool>) { Content() }
```

圆角 surface 的顺序固定为 padding → background → clipShape → shadow。`DSPressStyle` 在按下瞬间给一次轻触感，缩放 0.97；减弱动态时不缩放，改为 opacity 0.7。视觉胶囊可以是 34pt，但透明可点区域至少 `DS.Size.tapMin`，放在 Button label 内。纯图标按钮必须有完整 accessibilityLabel。

## 动效角色

所有动画只有一个入口：在改状态的那一处写 `DSMotion.animation(.角色, reduceMotion:, property:)`，给 `withAnimation`、`.animation(_:value:)` 或 transition 的 `.animation(_:)`。不直接写 `DSMotion.xxxAnimation`、`reduceMotionAnimation` 或自己判断减弱动态效果；`YubaiMotion` 只剩会话记录（`hasAppeared` / `claim`）、`saveToastDelay` 和两个关键帧半程时长，不再有动画。

| `DSMotion.Role` | Spring | 用在哪 |
|---|---|---|
| `.press` | snappy | 可点的块按下缩 0.97、松手回弹（`DSPressStyle`、`EntryPressEffect`、键盘键松手） |
| `.pressDim` | standard | 旧按钮样式按下变暗 0.75 |
| `.control` | snappy | 开关、分段、勾选框、日历翻月、周期预览标记、记一笔类型标签滑块 |
| `.chevronRotate` | snappy | 箭头旋转 |
| `.accordion` | standard | 抽屉、分类、展开区域的展开收起（设置分类行、用途抽屉、AA 分摊抽屉、问余白展开、复盘自定义区间、长提示条展开） |
| `.menu` | snappy | 长按菜单、常用菜单、小菜单、抽屉气泡、浮动卡菜单 |
| `.layout` | smooth | 面板进出、步骤切换、列表插删、搜索态 |
| `.scroll` | smooth | 替用户滚动：回到顶部、跳到最新一条 |
| `.progress` | smooth | 进度条、余额线描线 |
| `.stateChange` | standard | 原地换状态：标签页内容、选中颜色、提示行、高亮洗白、键的可用态 |
| `.number` | standard | numericText，仅变化的位 |
| `.barGrow` | standard | 日线柱长出，staggerDelay 0.012 |
| `.rowEnter` | smooth | offsetY 8，staggerDelay 0.04，首次出现 |
| `.popIn` | bouncy | 提示条、确认框出现，记一笔按钮松手回弹 |
| `.floatCard` | bouncy | 浮动账单卡出现，0.96 → 1 + opacity |
| `.dismiss` | smooth | 提示条、浮动卡、卡片离开 |
| `.sheet` | system | 原生 sheet，自定义 animation 为 nil |
| `.entrySheet` | smooth | 自绘的记一笔 / 全景半屏：跟手、松手按 smooth 回弹；减弱动态效果时只淡入淡出，松手直接回位、遮罩淡回 |

同一件事只用一个角色：分段滑块都是 `.control`，展开收起都是 `.accordion`，菜单弹出都是 `.menu`。新的状态变化先找已有角色；都不像再在 `design-tokens.json` 的 `motion.roles` 加一个，只能映射到 snappy / smooth / standard / bouncy 之一，然后跑生成脚本。需要 additive 行为时 `DSMotion.interpolating(DSMotion.snappyToken)`。不要把物理参数转换成 duration/bounce。

减弱动态效果只在 `DSMotion.animation` 里决定，`property` 写这处变化在减弱动态效果下还剩什么：

- `.movement`（默认）：位移、缩放、旋转、尺寸、滚动、数字换位，直接跳到终态（返回 nil）。
- `.opacity`：透明度、颜色、两段内容之间的淡入淡出，用 smooth 弹簧交叉淡化。
- 改状态处（`withAnimation`、容器上的 `.animation(_:value:)`）一律写 `.movement`：交叉淡化的事务会把版面变化一起带着动。
- 要在减弱动态效果下淡入淡出的视图，把动画挂在自己的 transition 上：`.transition(t.animation(DSMotion.animation(.角色, reduceMotion:, property: .opacity)))`，减弱时 `t` 用 `.opacity`。
- 只有单个视图、变化只是颜色或透明度（勾选框、按压变暗、遮罩）时，才在 `.animation(_:value:)` 上写 `.opacity`。
- 正常模式两种写法都返回角色自己的弹簧，`property` 不影响正常模式。
- 减弱动态效果只读 `@Environment(\.dsReduceMotion)`（显式 `dsReduceMotionOverride` → UI 测试开关 → 系统值）；不直接读 `accessibilityReduceMotion`。
- ButtonStyle 里不要 new 另一个 style 再调它的 `makeBody`（里面的环境值读不到）；按压用 `DSPressEffect` / `DSPressDim` modifier。

例外：设计系统 Gallery 的弹簧演示直接用 `DSMotion.snappyAnimation` 等四种弹簧，用来展示弹簧本身。自绘半屏的位移（入场、松手、收起）要继承手指速度，由 `SpringFlight` 直接取 `DSMotion.smooth` 逐帧采样，不经 `DSMotion.animation`；它的淡入淡出走 `.entrySheet` 角色。竹影由事件触发（`trigger`），两段 bouncy `SpringKeyframe` 各 `durationSwayHalf`，减弱动态效果时不摆。

`.animation(_:value:)` 只用于一个控件自己的外观变化（按压、开关、箭头、数字、勾选）；用户操作引起的跨视图变化在改状态处 `withAnimation(DSMotion.animation(...))`。循环使用 PhaseAnimator / KeyframeAnimator + SpringKeyframe（`DSMotion.Loop`），减弱动态效果时停住；hold 是停留，staggerDelay 是启动间隔，都不是缓动时长。

触感：`DSMotion.Haptic.save` success、`.overspend` warning、`.toggle` selection、`DSMotion.Press.haptic` light impact。快照用 `dsAnimationsEnabled = false` 冻结入场与循环，`dsReduceMotionOverride = false` 保持非减弱动态的终态；生产代码不覆盖系统无障碍设置。

## CSS → SwiftUI

- 半径只用 `.rect(cornerRadius: DS.Radius.x, style: .continuous)` 或 `Capsule(style: .continuous)`；分段内边距直接用 `DS.Size.segmentedInset`，同心内圆角为 `DS.Radius.s - DS.Size.segmentedInset`。高度通过 padding 表达内缩，不用其他 token 凑数。
- HTML block 填满，SwiftUI 默认贴内容；明确写 `.frame(maxWidth: .infinity)` / `.dsFillWidth()`。`calc(100% - 40px)` 是父容器两侧各 space-20，再填宽；`top:50%; translateY(-50%)` 用 ZStack/overlay 居中；`inset:0` 的 scrim 用 `.ignoresSafeArea()`。
- 不用系统毛玻璃和 Liquid Glass 外观：底栏、问余白条、开关、分段、半屏都按 token 自绘（底栏和半屏主体 `DS.Color.bg`，问余白条和浮动卡 `DS.Color.raised`）。
- 阴影仅 `DS.Shadow` 的 color/radius/x/y；网页 blur = SwiftUI radius × 2。spread 环用 shape.strokeBorder overlay；内描边用 strokeBorder。
- 字体只用 `Font.system` 的 SF Pro / SF Pro Rounded，数字 `.monospacedDigit()`，weight 只 regular/medium/semibold。不要通过 custom font 实现 Dynamic Type。
- 图标只用 `DS.Icon.*`（Remix Icon 与余白自绘，路径在 `design-tokens.json` 的 `icon.glyphs`），用 `DSIconView` 画；App 界面不用 SF Symbols，页面里不另画 SVG/Path 图标。控制中心按钮、App 快捷指令、小组件这些系统位置可以用 SF Symbols；品牌标（竹叶、余白标）不走图标库。环图是 Circle.trim 圆弧，不引入 Charts。
- 动效只经 `DSMotion.animation(.角色, reduceMotion:, property:)`；按压用 DSPressStyle；循环用相位或关键帧动画。

禁止：页面硬写 hex、radius、padding；`.cornerRadius()`；非 continuous 圆角；毫秒 easing、timingCurve；任意玻璃 blur；spread/inset 阴影；Font.custom；自制 SVG 图标；serif。旧装饰深度 blur 仅在系统材质无法替代时保留，并逐行注明 `// ds-allow-blur: 原因`；不要给新页面加豁免。

## 验收

```bash
python3 scripts/ui_consistency.py --self-test
python3 -m unittest discover -s scripts/tests
```

DEBUG 启动参数 `-YubaiDesignSystemGallery` 或 `YUBAI_DS_GALLERY=1` 打开 gallery；Release 无入口。单节快照用 `DesignSystemGalleryView(section:)`。

Xcode 上运行 `YubaiDesignSystemTests`；`DS_SNAPSHOT_RECORD=1` 记录全部，否则 `.missing` 记录缺失并校验现有基线。`DS_SNAPSHOT_EXPORT_DIR` 导出本次实际 PNG；通过 xcodebuild 传递时加 `TEST_RUNNER_` 前缀。基线固定 393pt、3×、zh_CN、大号默认字体、明暗各十节，共 20 张，动画冻结。`Section.snapshotSections` 将组件分为 `components-skeleton`、`components-numbers`、`components-entry`、`components-overlay-controls`，每张组件快照不超过 1600pt；完整 gallery 仍展示全部组件并保留跳转入口。`scripts/check-ds-snapshot-result.py --png-dir <目录>` 校验数量及像素，拒绝全透明或单一纯色 PNG；附加 xcresult summary 参数时同时校验预期的记录断言。

`.github/workflows/design-system.yml` 仅支持手动 dispatch，record 默认 false，video 默认 true。仅在任务明确授权时触发；取回 PNG、`__Snapshots__` 与 MP4 审阅。`design-system-motion` 分片只在显式选择时运行，排除默认门禁。仓库变私有时先问 owner：macOS 计费倍率 10×。完整管线与可见文案清单见 `docs/design-tokens.md`。
