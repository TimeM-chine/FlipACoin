# GOAL-003 · 收藏与成长

- Status: commit_pending
- Priority: P1
- Source: user
- Owner / Session: Owner 决定经济与试玩（2026-12-15 Phase 0 原话批准「按推荐方案批准并开始」），Gemini Neon 实现
- Branch: main
- Base Commit: fa9e7a691017ad2ac5933b12385a27fc884b00e3
- Depends On: [GOAL-001](GOAL-001.md)（`85dc4d0`）、[GOAL-002](GOAL-002.md)（`b08cd5a`，验收提交 `fa9e7a6`）
- Conflicts With: 其他装备、奖励、数据层或翻币结算任务
- AcceptanceMode: hybrid
- Risk: high（物品拥有权、持久化、成就与经济隔离）
- Verifier: independent_ai
- ReviewFocus: 多条解锁路径同时满足、重进与迟到消息下是否重复授予；存档兼容、付费权益与真实玩家统计是否相互隔离；未拥有直接装备或商店越权购买成就币是否被服务端拒绝。
- RequiredEnvironment: macOS BOOTSTRAP、Studio MCP Edit / Play（Place `132442104506631`, Universe `10039340550`），1 客户端，Rojo 短脚本探针确认同步与撤回。仅 Owner Studio 测试账号，持久化须真实 DataStore、Stop、Play。
- RequiredContext: [总规划](../THE_LUCK_UPDATE.md)「阶段交接与风险」「统一视觉与资产」；[PROJECT_LOGIC](../PROJECT_LOGIC.md) §7.4a、§7.4b、§8.4、§9.4–9.5；[FRAMEWORK](../FRAMEWORK.md) §8 规则 42、4–6、16–19、24–31、32–36、38–41；[UI_ARCHITECTURE](../UI_ARCHITECTURE.md)「AI Workflow」「Generated Icon Assets」；[MCP_TESTING](../MCP_TESTING.md)「StudioTestBridge」「清理清单」；[GameConfig](../../src/ReplicatedStorage/configs/GameConfig.lua) 的 `IsPublished`、`DailyGoals`、`ComboNamesByHeadsCount`。
- ValidationBudget: 子任务静态、格式、确定性数据矩阵各一轮，集成回归和真实重进按下方场景；收尾全差异复查。
- OwnerInteractionBudget: 15 分钟
- RuntimeRounds: 1（Owner 试玩）

## Goal

玩家能在 Collection 中选定一枚未获得的硬币或藏品，看到真实来源、稀有度、条件和进度并追踪至 GoalBar；达成条件后自动幂等解锁、可在 Collection 中装备并在真实 DataStore 重进时保持；可选 Profile 页清晰呈现个人纪录、每日目标、成就/称号（可隐藏）与未被污染的 Auto 翻币摘要。

## Scope

### 已批准 Phase 0 方案（Owner 2026-12-15 批准「按推荐方案批准并开始」）

1. **视觉、语言与资产策略**：沿用 **Cozy Cartoon Tavern** 美术风格与 **English** 正式文案，遵守 README Non-Goals；新生成缩略图与成就/Profile 图标统一图集生成、去背边缘复查后上传 Roblox 接入 `src/ReplicatedStorage/configs/Textures.lua`（并保留本地母版与清单于 `assets/ui_v3/`）；Studio 新建资产均含 `Temporary Build By AI` 标记。
2. **首批两枚解锁硬币**（基础属性 `coinMultiplier = 1.0, luckBonus = 0`，0 经济通胀，进服与事件均幂等追溯，拥有权与当前装备分离）：
   - `coin_ember` · **Ember Coin**（`Rare`, `source = "achievement"`, 条件：首次达 3 连胜 `bestStreak >= 3`）
   - `coin_twin_crest` · **Twin Crest Coin**（`Rare`, `source = "achievement"`, 条件：方案 A — 首次解锁 2 枚同时翻币 `rebirthTree.polishedStart >= 1`）
   - 隔离约束：`EcoSystem:RequestShopPurchase` 拒绝购买 `source ~= "shop"` 物品；`Onboarding.GetCoinPurchaseTarget`、默认下一目标推荐与 `FakePlayerSystem` 随机硬币池排除成就币。
3. **成就、里程碑、隐藏收藏与称号**（0 现金奖励）：
   - `streak_3`（**Ember Ignited**，3 连胜）→ 解锁 `coin_ember` + 称号 `Hot Hand`
   - `twin_coins`（**Double Toss**，Coin Spread Lv.1）→ 解锁 `coin_twin_crest` + 称号 `Twin Tosser`
   - `collector_5`（**Tavern Collector**，拥有 ≥ 5 枚硬币）→ 里程碑图章 + 称号 `Coin Collector`
   - `hidden_edge_stand`（**On the Edge**，隐藏，服务端真实 `outcome.edgeStand`）→ 隐藏线索 `???` → 解锁称号 `Edge Walker`
   - `hidden_perfect_five`（**Table Legend**，隐藏，服务端真实 5/5 `comboKey == "jackpot"`）→ 隐藏线索 `???` → 解锁称号 `Table Legend`
   - 称号复用现有 `onPlayerHead` 层级显示，`equippedTitle = ""` 即隐藏；引导未完成时不覆盖头顶引导提示。
4. **个人纪录与新增持久字段**（实测 `GameConfig.IsPublished = false`，按 Rule 40 不维护生产旧档迁移层，靠 `ProfileStore:Reconcile()` + 服务端规范化；绝不根据余额倒推历史）：
   - 补齐 `lifetimeFlips`（轮数 Rounds）、`lifetimeHeads`（正面总枚数）、`lifetimeCashEarned`（累计翻币收益）、`bestStreak` 的实时服务端同步与 `ClientData` 更新。
   - 新增 4 个持久字段（全链路同批落地 `Keys.DataKey` + `DefaultData` + `DebugData` + 读写点 + `ClientData` 消费者）：
     - `trackedGoal`（`string`, 默认 `""`, 格式 `"category:itemId"`）
     - `achievements`（`table`, 默认 `{}`, `{ [achievementId] = true }`）
     - `equippedTitle`（`string`, 默认 `""` 表示隐藏）
     - `records`（`table`, 默认 `{ bestSingleFlip = 0, perfectFives = 0, edgeStands = 0, luckyRerolls = 0 }`，方案 1 持久化并标注 `Tracked from this update`）
5. **每日目标、GoalBar 追踪与 Auto 摘要**：
   - Collection 顶部显示收集数（`owned / total`），区分 `Starter / Shop / Achievement / VIP·Bundle Shortcut / Owned / Equipped`，支持对未拥有物品点击 `Track / Untrack`。
   - 追踪时替换 HUD `GoalBar`（基础首翻/首升引导期间保持引导优先），取消或达成后恢复默认成长目标；GoalBar 支持在「当前目标」与「每日目标进度」间轻量切换。
   - 每日目标复用 `GameConfig.FlipACoin.DailyGoals` 与 `dailyClaim.flipACoinGoals`，保持自动单次到账，UI 仅显示进度与 `Claimed`，无二次领取按钮。
   - Auto 摘要：`RequestFlip` 传入客户端递增 `autoSessionId` 与 `isAutoFlip`（仅 Auto 触发为 `true`），服务端校验类型并原样回传在 `FlipResolved`；客户端仅统计匹配当前连续自动阶段 `autoSessionId` 且 `isAutoFlip == true` 的已确认 `outcome.reward`、次数与时长，排除手动混点、升级/商店消费、充值、每日奖励、旁观分红与重生重置。
   - 新增可选 `Windows.Profile`（TopNav 入口，窄屏入 `MoreDrawer`），收纳 Records / Daily Goals / Achievements & Titles / Auto Summary，无强制弹窗或常驻菜单。
6. **既有经济基线不变**：`coin1–10` / `desk 1–8` / `chair 1–11`、VIP/Apex 付费权益、Rebirth 门槛与永久树数值均 100% 保持现状。

### 子契约与推进顺序

- [GOAL-003-01](GOAL-003-01.md)（Subtask A · 藏品与成就资产，`medium`）
- [GOAL-003-02](GOAL-003-02.md)（Subtask B · 权威数据、解锁、称号与逻辑回归，`high` — **须完成真实 DataStore 往返与独立 AI 审查收敛后方可进入 C**）
- [GOAL-003-03](GOAL-003-03.md)（Subtask C · 收藏展示、追踪、个人页、每日与 Auto 摘要 UI，`medium`）

### 回退策略

回退时先停用新增追踪/称号/成就触发入口，保留 `ownedCoins`、`achievements`、`records`、`equippedTitle`、`trackedGoal` 定义与可读性；不得删玩家数据或覆盖既有付费商品 ID。修改 Studio 实例前保留快照记录以便精确恢复。

## Out Of Scope

真实付费商品调整、自动发布、生产数据操作、修改既有装备或重生树经济数值、大型任务树、交易、额外结算货币及重做前两期主界面。

## Acceptance Criteria

- [x] AC-1 收集分子分母、来源、稀有度与可达条件一致。切页、追踪、取消、解锁和装备后状态正确。`coin_ember` 与 `coin_twin_crest` 在模型、缩略图、桌面 1–5 枚落点和双面结果中一致。
- [x] AC-2 老账号已满足条件追溯、新号恰好达标、重复达标、同时达标、离开重进、未拥有直接装备及试图商店购买成就币均有明确权威结果。无重复授予、越权、付费权益损失或伪造历史纪录。
- [x] AC-3 个人纪录明确区分轮数（Rounds）与正面数（Heads）。每日目标跨日刷新、单次自动到账且无二次领取入口。Auto 开停、手动混用、换装、消费、每日奖励、旁观分红和重生不污染本次 Auto 统计。称号可在头顶显示并随时隐藏。
- [x] AC-4 Owner 账号真实 DataStore 重进验证各字段持久性与旧档兼容，正式配置与批准的经济对照表一致（既有数值 0 漂移）。
- [x] AC-5 首翻到双币、换装、全桌结果、图鉴、回流串玩无前两阶段回归。提交实装资源索引、交接文档、Owner Phase 3 反馈及 Phase 4 独立审查收敛闭环。

## Validation

### Required Cheap Checks

- [x] StyLua (`--check`)、Selene (`--allow-warnings`)、`python3 tools/framework/framework_tool.py framework-check`、`git diff --check`。
  - Result: Pass
  - Evidence: 全差异 17 个 Luau 文件 Selene 0 errors / 0 warnings / 0 parse errors；新建/整洁文件 StyLua 0 diff（旧文件版本差异按 BOOTSTRAP advisory 记录）；`framework-check` PASS；`git diff --check` clean。
- [x] 确定性逻辑与经济矩阵回归（`tools/luneTests/specs/goal3_collection_progression.spec.luau`，本机未安装 Lune 按规则记录，已在 Studio Edit 同源模块跑完 39 项确定性断言矩阵）。
  - Result: Pass（Lune CLI 本机未安装，已用 Studio Edit 同源确定性矩阵覆盖）
  - Evidence: 初轮 34/34 PASS + B-2/B-6 扩展 3 项 + P3 跨日展示 `GetDisplayDailyGoals` 扩展 2 项全量 PASS，0 FAIL。

### Conditional Runtime Checks

- [x] Rojo 实时同步短脚本探针（写入 `-- rojo-sync-probe-goal3` → MCP `script_read` 确认出现 → 撤回并再次确认清除）。
- [x] Owner 账号真实 DataStore 持久化往返（`IsDebug = false` → Play 权限拒绝/限频/追溯/同时与连锁解锁/切装/称号/记录 → Stop → Play 核验全部 7 项持久字段与 4 项付费 GamePass 完整保持 → 头顶称号显隐验证 → 恢复原始 Owner 快照与 `GameConfig.IsDebug = true`）。
- [x] 改动 UI 页面 4 档设备模拟器（`iphone_7` / `iphone_17_pro` / `ipad_9th_generation` / `hd_720` / `hd_1080`）边界/重叠核查 + `screen_capture` 视觉复查与 4 项细节打磨 + `StopSimulationAsync()`；Play 冒烟通过追踪、解锁装备、新币桌面 3D 渲染、每日只读与切换、跨日 0 进度渲染、称号显隐、Auto 摘要 0 污染及在途/速启隔离（停止或开窗前发出的在途 Auto 翻币准确入账、速停速启不污染新段且保留旧段）与 `SystemMgrRegression`（13 cases PASS）。

### Exceptional Owner-Run Checks

- [x] Phase 3 Owner 单客户端试玩（2026-12-16 完成，1 轮）：Owner 实玩反馈「我体验下来感觉没什么问题，可以Commit然后push了吗」（核心循环通过，0 新增缺陷，0 平衡或交互修改项）。

## Actual Changed Files

- `src/ReplicatedStorage/configs/Keys.lua`
- `src/ReplicatedStorage/configs/DefaultData.lua`
- `src/ReplicatedStorage/configs/Textures.lua`
- `src/ReplicatedStorage/Systems/EcoSystem/Presets.lua`
- `src/ReplicatedStorage/Systems/EcoSystem/init.lua`
- `src/ReplicatedStorage/Systems/EcoSystem/ui.lua`
- `src/ReplicatedStorage/Systems/CoinFlipSystem/Presets.lua`
- `src/ReplicatedStorage/Systems/CoinFlipSystem/init.lua`
- `src/ReplicatedStorage/Systems/CoinFlipSystem/ui.lua`
- `src/ReplicatedStorage/Systems/CoinFlipSystem/Modules/Onboarding.lua`
- `src/ReplicatedStorage/Systems/PlayerSystem/Presets.lua`
- `src/ReplicatedStorage/Systems/PlayerSystem/init.lua`
- `src/ReplicatedStorage/Systems/PlayerSystem/ui.lua`
- `src/ReplicatedStorage/Systems/RebirthSystem/init.lua`
- `src/ReplicatedStorage/Systems/FakePlayerSystem/init.lua`
- `src/StarterGui/UIRuntime/uiClient.client.lua`
- `tools/luneTests/specs/goal3_collection_progression.spec.luau`
- `assets/ui_v3/`（`MANIFEST.md`、图集母版、棋盘格复查表与 9 枚 256×256 PNG）
- Studio 资产与 UI（均含 `Temporary Build By AI` 标记）：
  - `ReplicatedStorage.Systems.CoinFlipSystem.Assets.Coins/{coin_ember, coin_twin_crest}`
  - `StarterGui.UIRoot.Windows.Collection.{Header.ProgressPill, Body.Content.DetailPane.TrackButton, DetailOverlay.TrackButton}`
  - `StarterGui.UIRoot.Scene.CoinFlipHUD.{GoalBar.ModeChip, BottomCenter.AutoSummaryPill}`
  - `StarterGui.UIRoot.Persistent.TopNav.ProfileButton`
  - `StarterGui.UIRoot.Windows.Profile`

## Decisions / Deviations

- 2026-12-15 Phase 0：实测 `GameConfig.IsPublished = false`，按 `FRAMEWORK` 规则 40 省略生产旧档迁移层，采用 `ProfileStore:Reconcile()` + 服务端规范化。
- 2026-12-15 Phase 0：经济基线测算确认既有装备（`coin1–10` / `desk 1–8` / `chair 1–11`）与 Rebirth 永久树（`Coin Spread / Chain / Quick / Lucky Start`）数值、价格与付费权益均保持不变；新增两枚成就币采用基础属性 `1.0x / +0% Luck`，0 经济通胀。
- 2026-12-15 Phase 0：Owner 明确批准推荐方案（原话「按推荐方案批准并开始」）：Twin Crest 采用方案 A（`Coin Spread Lv.1` 解锁 2 枚同时翻币）、新事件纪录采用方案 1（持久化 `records` 并标注 `Tracked from this update`）、图标采用方案 A（上传至 Roblox 接入 `Textures.lua`）。
- 2026-12-15 Phase 1（`GOAL-003-02` 高风险独立审查收敛）：修复 `B-1`（跨系统 `stateVersion` 单调校验与 `ClientData` 合并补丁）、`B-2`（`Onboarding.lua` 全路径排除成就币）、`B-3`（`RequestEquipTitle` / `RequestSetTrackedGoal` 0.2s 限频与空操作短路）、`B-4`（`GetAllData()` 失效保护与 `SetOneData` 返回检查）、`B-5`（5 处解锁路径统一透传 `newlyUnlockedAchievements`）、`B-6`（`math.huge` / 冗余键 / 严格布尔硬化），Round 2 复审全项 `Closed`。
- 2026-12-15 Phase 1（`GOAL-003-03` 实测修复）：将误用的 `ScheduleModule.RemoveSchedule` 修正为 `ScheduleModule.CancelSchedule`；根据 4 档截屏完成 `TrackButton` 留白、`ProfileButton` 字高、`EventSection` 底距与 `NARROW_NAV_WIDTH = 1120` 优化。
- 2026-12-15 审查修复（全项接受并修复）：[P2] `CoinFlipSystem/ui.lua` 停止或开窗时保留 `sessionId`、引入 `previousAutoSummary` 隔离在途 Auto 回包（停止/开窗不漏计，速停速启不污染新段）；[P3] `CoinFlipSystem/Presets.lua` 新增 `GetDisplayDailyGoals(dailyClaim, now)` 并由 `CoinFlipSystem/ui.lua` 与 `PlayerSystem/ui.lua` 结合 `Workspace:GetServerTimeNow()` 渲染跨日 0 进度；移除无读者的 `newlyUnlockedAchievements`、`equippedTitleChanged`、`TableSeatSystem` 座位称号字段及 `RequestEquipTitle` 冗余全桌广播；移除 `PlayerSystem` 重复的 `clearTrackedGoalIfOwned`（统一由 `EcoSystem:GetLoadoutState` 的 `normalizeTrackedGoal` 清理）；修复 `FakePlayerSystem.getRandomShopItemId` 空池回退至默认装备；精简 Profile 不可达的 `Running Now` 分支。全量复验 Selene 0 errors / 0 warnings、`framework-check` PASS、`SystemMgrRegression` 13/13 PASS 及 Studio Play 实测通过。
- 2026-12-16 复审 P3 修复：`CoinFlipSystem/ui.lua` 抽取 `getDisplayAutoSummary()` 统一 Profile 与 HUD `AutoSummaryPill` 的回退口径，并在 `previousAutoSummary` 收到在途回包且当前段已停为 0 翻时唤起 `showStoppedAutoSummaryPill()`（6 秒隐藏）。实机 Play 双时序（回包先到后停 / 先停后到）均验证通过。

## Handoff / Next

- **当前位于 Phase 5（`commit_pending`，待 Owner 提交并锚定 commit hash）**：所有 AC（`AC-1`–`AC-5`）、Owner Phase 3 试玩反馈与 Phase 4 全切片独立 AI 终审均已通过并收敛；待提交后记录 `AcceptedCommit` 并将 `GOAL-003` 及子契约 `01`–`03` 转为 `accepted`。
- **The Luck Update 三期版本交接摘要（[THE_LUCK_UPDATE](../THE_LUCK_UPDATE.md)）**：
  - [GOAL-001 · UI 与交互重建](GOAL-001.md)：已验收（`85dc4d0`），完成暖金酒馆 UI v3、3D 灯光、30 枚自绘贴图与 `expectedLevel` 防重入（物理触控/手柄硬件实操记为 `Owner-Deferred`）。
  - [GOAL-002 · 翻币与全桌反馈](GOAL-002.md)：已验收（`b08cd5a`），完成 1–5 枚交错扇形落点、Lucky Reroll / Edge Stand、分档 VFX/SFX 与 Perfect Five / Table Bonus 连发叠字（双人实测未执行，已单端与服务端分支核验）。
  - **GOAL-003 · 收藏与成长（本契约，`commit_pending`）**：完成 `coin_ember` / `coin_twin_crest` 3D 资产与 9 枚 `assets/ui_v3/` 图标接入 `Textures.lua`、4 项持久字段与幂等成就/称号/纪录引擎、Collection 追踪与 GoalBar 切换、可选 `Windows.Profile` 及 0 污染 Auto 摘要（含在途/速停速启隔离与跨日 0 进度展示）。
  - **未验证/遗留提醒**：Studio 新建实例/UI 均保留 `Temporary Build By AI` 标记待美术替换；本机未装 Lune 二进制（已由 Studio Edit 同源 39 项确定性断言矩阵覆盖）；真实多人跨端同桌观感待双客户端联机体验；发布前由 Owner 统一评估 `GameConfig.IsPublished` 与线上参数。

## Review / Acceptance

- AcceptedBy: Owner（2026-12-16 Phase 3 试玩确认「我体验下来感觉没什么问题，可以Commit然后push了吗」）+ `independent_ai` Phase 4 全切片独立审查收敛（`546b2d1f-248b-4366-a1ad-3e6d45bf1278`，Round 2 `PASS`：`B-1`–`B-6`、`R-P2-InFlight`、`R-P2-RapidRestart`、`R-P3-DailyRollover`、`R-P3-RapidRestartHUD`、`R-Clean-UnreadSync`、`R-Clean-TableSeat`、`R-Clean-TrackedDup`、`R-Clean-FakePool`、`R-Clean-ProfileRunningNow`、`F-1` 全项 `Closed`）
- AcceptedCommit: commit_pending（待 Owner 提交后补录）
- AcceptanceDisposition: `AC-1`–`AC-5` 全项 **Pass**（待提交锚定后转 `accepted`）
- Owner-Deferred Items: None
- Evidence: 见 [GOAL-003-01](GOAL-003-01.md)–[GOAL-003-03](GOAL-003-03.md)、[MANIFEST.md](../../assets/ui_v3/MANIFEST.md)、全差异静态检查（Selene 0 errors / 0 warnings，`framework-check` PASS，`git diff --check` clean）、39/39 同源确定性断言矩阵、Owner 真实 DataStore Stop → Play 往返与快照恢复、`SystemMgrRegression` 13/13 PASS、4 档视口截屏复查、Play 实测（含 Auto 0 污染/在途/速停速启双时序、跨日归零、称号显隐）及 Phase 4 独立终审收敛记录。
