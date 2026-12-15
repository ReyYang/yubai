# State

App 的状态，每块一个 `@Observable` 对象，各有一个主人。视图读具体的那块（`store.ledger.funds`、`store.navigation.toast`），只在自己读的属性变了时重算；`AppStore` 上的子对象都是 `let`，读它们本身不登记观察。

| 对象 | 管什么 | 谁改 |
|---|---|---|
| `LedgerState`（+Derived） | 当前账本、切片、派生值缓存与 revision；加载、锁定、写盘、撤销快照 | 只有 AppStore（`setLedger`、`update`、同步、恢复） |
| `SyncState` | 本机 / iCloud 位置、同步进度、待上传版本、版本冲突 | AppStore 的同步方法（`LedgerSync.swift`） |
| `NavigationState` | 标签页、sheet、设置页弹层与表单草稿（`ActiveDraftGuard`：快捷入口打断、返回确认、后台 10 分钟过期）、提示条、撤销条、错误、根路由与滚动请求 | 视图的动作和 AppStore |
| `EntrySession` | 记一笔 sheet、留着的草稿、保存 / 删除 / 撤销动效触发器、回执 | AppStore 的保存动效方法和记一笔 sheet |
| `OverviewState` | 全景分段、周期、自选范围、周期弹层、账户估值弹层 | 全景页和 AppStore |
| `ImportOrganizationState` | 整理进度、出错、收起的提示、后台任务（正在整理的批次集合在 `LedgerState`） | AppStore 的整理方法（`IntelligenceRuntime.swift`） |
| `BillSelectionState` | 首页多选：是否在挑、挑了哪几笔（勾一笔只让勾框、行底色和两条栏重算） | 首页的行与底栏；AppStore 的多选动作，以及离开首页、进后台、深链记一笔、换账本时结束 |
| `AskController` | 问余白对话、打开请求、记忆整理进度、最近问题 | 问余白页面和 AppStore |

## 协调

- `AppStore` 只持有这些对象和不可变配置（fixture），自己不存业务状态。跨对象的效果都写成 AppStore 上的显式方法，不用 `didSet` 连锁改别的对象：
  - `setLedger(_:)`：换了账本 id → 结束问余白对话、清撤销条、`resetRootNavigation()`；账本变了 → 长按菜单跟着它的账单走。启动和 fixture 用 `install(_:)`，不触发这些。
  - `resetRootNavigation()`：导航、全景、记一笔各自 `reset`，并调用 `selection.end()` 结束首页多选。
  - `setOrganizingBatches(_:)`：整理批次只存在 `LedgerState`（首页任务和攒钱卡片依赖它）。
- 账本只经 `update` / `apply` / 恢复 / 同步写入，不直接改 `LedgerState.ledger`。
- 新状态先想它属于哪块；属于两块的，放在主人那里，由 AppStore 的方法同步给另一块。
