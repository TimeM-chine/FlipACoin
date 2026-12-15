# GOAL-002 · 翻币与全桌反馈

- Status: commit_pending
- Priority: P1
- Source: user
- Owner / Session: Owner 审批与试玩，Gemini Neon 主实现，2026-12-15 Phase 0 获批进入 Phase 1
- Branch: main
- Base Commit: 0d970d092f1bffe6c286571c82a04f3499a0a52c
- Depends On: [GOAL-001](GOAL-001.md) 已于 `85dc4d0` 验收并提交至 `0d970d0`（工作区干净）。`GameConfig.IsPublished = false` 已从源码核实。
- Conflicts With: 同时修改 EffectSystem、MusicSystem、AnnouncementSystem、CoinFlipSystem/ui、RebirthSystem/ui 及相关 Studio 特效/音源资产的工作（当前无冲突 Active）。
- AcceptanceMode: hybrid
- Risk: medium（现有服务端结果的客户端动作、VFX、音频层次、HUD 反馈与 Perfect Five / Table Bonus 通知去重路由；不改结算公式、概率、奖励数值、冷却与存档字段）
- Verifier: independent_ai
- ReviewFocus: 表现链中断或重放不得改变结算或阻塞下一轮；观察者、假人与离座/换装/重生后资源与相机隔离；Perfect Five / Table Bonus 归属准确且不重复庆祝或误报发奖。
- RequiredEnvironment: macOS BOOTSTRAP，Flip A Coin Studio MCP（`placeId: 132442104506631`, `universeId: 10039340550`），Rojo 双向注释探针确认同步，Studio 资产另查，默认 1 客户端。
- RequiredContext: [总规划](../THE_LUCK_UPDATE.md)「统一视觉与资产」「阶段交接与风险」；[PROJECT_LOGIC](../PROJECT_LOGIC.md) §7.3b、§7.4c、§8.4；[FRAMEWORK](../FRAMEWORK.md) §8 规则 42、5–6、16–21、25–28、32–36、40；[MCP_TESTING](../MCP_TESTING.md)「框架回归与 Flip A Coin Studio QA 情景」「清理清单」。
- ValidationBudget: 每个子任务一轮静态、格式、结果矩阵及演出核验，收尾全差异复查与 Studio QA 情景复跑。
- OwnerInteractionBudget: 15 分钟
- RuntimeRounds: 1（Owner 试玩）

## Goal

玩家能从落币动作、声音和收益文字辨认普通结果、连胜、幸运重掷、立币与全桌奖励，连续自动翻币时仍看得清币面、下一步操作和桌友动态。

## Scope

### Phase 0 审批摘要

- **Phase 0 批准记录（2026-12-15）**：Owner 原话批准「批准」当前 Phase 0 默认方案：强化现有 `Table Bonus`（Perfect Five 共享 `$15`）全桌共同庆祝与去重归属，不引入 `Golden Coin` 与 `Table Fever` 新经济机制；延续 **Cozy Cartoon Tavern** 风格与英文正式文案；Studio 精调 VFX 与音效并复用已验证加载资源（新建/修改 Studio 实例加 `Temporary Build By AI`），不自动上传外部资产；遗留未注册 `WeaponSystem` 的 `1489924400` 仅定位记录、不擅自删除旧目录。
- **环境与基线核验**：
  - Studio Place：`Flip A Coin (placeId: 132442104506631, universeId: 10039340550)`，Edit 模式。
  - Rojo live sync：通过 `src/ReplicatedStorage/Systems/CharacterSystem/ui.lua` 临时注释双向探针确认同步并清除。
  - `GameConfig.IsPublished = false`（`src/ReplicatedStorage/configs/GameConfig.lua` 第 5 行）。
  - 变更前 Studio 快照：已保存至本会话 scratch `goal2_studio_snapshot_before.json`（含 `SoundService.SFX`、`EffectSystem.Assets` 与 `coin7` 完整属性清单）。

### 一轮翻币的表现

| 时点 | 本人 | 同桌观察者 |
|---|---|---|
| 起手与飞行 | 立即反馈已受理，手动可短暂跟随，Auto 保持稳定视角。按实际币径自适应规划 1–5 枚无重叠扇形落点 | 在对应座位播放，绝不接管本机镜头 |
| 反面 / 正面 | 反面轻响，保底额可读；正面暖金短闪和清脆音。总收益只出现一次 | 简短落地提示与降噪低音量，避免遮挡本人 |
| Lucky Coin / Edge Stand | 有真实 `luckyCoinReroll` 证据时显示反面轻触→翡翠金弹起→最终面与文案；有真实 `edgeStand` 时显示短暂竖立微摆、青金高光与额外 `$8` 保连胜说明。不可编造中间过程或泄露隐藏保底 | 低干扰特殊姿态或光环 |
| 连胜与组合 | 按既有阈值（3 / 5 / 10 / 20 / bestStreak）逐级强化低遮挡火焰/光效与上升音阶，HUD 展示升温与下一可达连胜节点；中断时明确收束。正面数与连胜轮数分别表达 | 在真实座位上突出高连胜（`hotStreakSpotlight`），玩家更换、中断和离座时清理 |
| 首次双币 / Perfect Five | 解锁预览（`UnlockBanner`）和首次实际双币（`FirstMultiCoinBanner` + 升级版 `multiCoinReveal`）区分。Perfect Five 合并组合、收益与共享提示，不重复弹两条通知 | 获奖真实桌友收到唯一一条含触发者与实际 `+$15` 到账的通知；未获奖旁观者或假人触发仅显示 5/5 庆祝，绝不显示到账 |

### 子任务分解与独占写入边界

所有子任务均为 `medium`，互不重叠写入范围，按 A → B → C 顺序执行并各自通过静态检查与推进信号：

| 顺序 | 子契约 | 独占写入范围 | 风险 | 推进信号 |
|---|---|---|---|---|
| A 动作、VFX 与资源 | [GOAL-002-01](GOAL-002-01.md) | `src/ReplicatedStorage/Systems/EffectSystem/{init.lua, Presets.lua}`；Studio `ReplicatedStorage.Systems.EffectSystem.Assets`；若 `coin7` 贴图坏损则同步修复 | medium | 1–5 枚无边缘相交，正反面与 Lucky Reroll / Edge Stand 清晰，快速下一轮/换装/重生/离座无遗留，低粒子生效，3 个审计 ID 定位完成 |
| B 声音与全桌去重 | [GOAL-002-02](GOAL-002-02.md) | `src/ReplicatedStorage/Systems/MusicSystem/{init.lua, Presets.lua}`；`src/ReplicatedStorage/Systems/AnnouncementSystem/{init.lua, Presets.lua, ui.lua}`；`src/ReplicatedStorage/Systems/CoinFlipSystem/init.lua`（仅限 Perfect Five / Table Bonus 通知去重路由，不改结算与发奖）；Studio `SoundService.SFX` 模板参数 | medium | 音阶/正反面/特殊事件可辨，Auto 降疲劳、静音与观察者降噪生效；Perfect Five 对触发者/获奖桌友/未获奖者/假人输出准确唯一提示 |
| C 结果与成长 HUD | [GOAL-002-03](GOAL-002-03.md) | `src/ReplicatedStorage/Systems/CoinFlipSystem/ui.lua`、`src/ReplicatedStorage/Systems/RebirthSystem/ui.lua`；若需轻量视觉联动则仅限 `UIRoot.Scene.CoinFlipHUD.{TopLeft.Streak, BottomCenter.ResultBanner}` | medium | 重掷、立币、连胜升温/中断、下一节点、组合与首秀衔接无重复且不阻塞下一轮，总收益仅出现一次，四档设备无遮挡 |

## Out Of Scope

重写结算、提高奖励或概率、修改冷却、引入 Golden Coin / Table Fever、增设付费机会、图鉴及成就存档、重建酒馆地图、删除未注册 `WeaponSystem` 目录、自动上传外部资产。未批准的候选事件不得出现虚假预告。

## Acceptance Criteria

- [x] AC-1 手动与自动的 1–5 枚结果均与服务端一致。各币不互相压盖，特效退去可辨币面；快速下一轮、换装、重生和离座均恢复相机并清理临时对象。
- [x] AC-2 连胜递增、中断、刷新纪录、重掷、立币及各组合有可区分的反馈，静音仍可读。不改翻币时间、实际收益或每日进度，不额外请求结算。
- [x] AC-3 Perfect Five 显示正确触发者和获奖范围，同一结果不得重复庆祝或发奖。假人不能触发真实玩家奖池；旁观动作不覆盖本人结果。
- [x] AC-4 逐项定位[审计](../THE_LUCK_UPDATE.md#体验审计)中的资源错误（`1489924400`、`203785492`、`135439525963866`），替换确认影响主线的坏损资源并验证加载。提交关键画面、声音清单、原始依赖、测试边界及恢复路径。

## Validation

### Required Cheap Checks

- [x] BOOTSTRAP 格式（StyLua）、Selene、framework-check、`git diff --check`；对照改动前后服务端结算、概率、发奖与冷却参数 0 改动。结果矩阵覆盖正面数 0–币数、完美条件、连胜递增/断点/新纪录、Lucky Reroll、Edge Stand、本人/桌友/假人、重复与迟到结果。
- Result / Evidence: Pass（2026-12-15 Phase 2 全差异复跑：`stylua --check` 8 个修改/重写脚本 0 diff；`selene --allow-warnings` 9 个修改脚本 0 errors / 0 warnings；`framework-check` PASS；`git diff --check` 干净；`CoinFlipSystem/init.lua` 仅 +8/-6 行通知去重路由，`GameConfig.lua` / `CoinFlipSystem/Presets.lua` / `EcoSystem` / `RebirthSystem` / `DefaultData` / `DebugData` / `Keys` 均 0 diff）。

### Conditional Runtime Checks

- [x] 通过 Studio Play 的 `SystemMgrRegression`（`ok=true`, 13 cases, 0 notVerified）、`freshRun`、`multiCoin2`–`multiCoin5`、`edgeStand`、`perfectFive`、`notificationPriority`、连续 Auto 翻币（3 次完整翻币 + 停机）与受控 Lucky Reroll / Streak Break 表现测试取证：
  - 1–5 枚落点净距实测：2 币 `+0.257` studs、3 币 `+0.242` studs、4 币 `+0.216` studs、5 币 `+0.233` studs；5 币对左侧桌搭蜡烛净距 `+0.310` studs（自审首轮实拍发现旧宽扇形左侧第 1 枚与蜡烛相交，已改为 2+3 交错扇形并复拍确认 0 遮挡）。
  - `perfectFive`：1 次点击仅增加 1 次 `lifetimeFlips`（`0->1`），`ResultLabel="5/5 Perfect Five! +$ 200"`，触发者 `notifyCount=0`（无自我重复横幅）。
  - `edgeStand`：`ResultLabel="Edge Stand! Streak kept · +$ 12"`（总收益仅出现一次），左侧硬币竖立微摆并稳定立于桌面，相机归位 `Custom`。
  - 受控 `LuckyReroll` / `StreakBreak`：`ResultLabel="Lucky Reroll! 2/3 Pair! +$ 45"`、`Streak="3 / NEXT 5"`；断连胜 `ResultLabel="0/3 Heads · Streak ended · +$ 6"`、`Streak="0 / STREAK"`（注：受控前端呈现验证不代表自然触发率）。
  - 静音与观察者音频：`SetSfxVolume(0)` 后 `PlayLocalSfx` 返回 `nil`；观察者 `headsWin` 被屏蔽（`nil`），`coinLand` 降噪为 `0.090`；个人连胜 `headsWin` 音高 `1.000 -> 1.100`。
  - 低粒子设置：`ChangeSetting(effects=0)` 后 `GetParticleRateFactor() == 0` 且 `PlayInsideEffects` 显式关闭持续发射器；恢复 `effects=1` 正常。
  - 连续 Auto：运行中 `camDuringAuto=Custom`（不抢镜头），停机后 `camAfterStop=Custom`、`Auto: Off`，控制台 0 新增错误或警告。
- [x] 3 个审计资源 ID 核验（AC-4）：`135439525963866`（`coin7.coin.TextureID`）连同全部 244 项主线资产 `PreloadAsync` 全部 `Success`；`1489924400` 仅位于未注册旧目录 `WeaponSystem` 3 处 `HitSound`（按 Phase 0 决议保留仅记录）；`203785492`（`"Pop Close Sound"`）在全 Place 实例与脚本 0 匹配、主线与 `StarterGui.UIRoot` / `CoinFlipTable` / `SoundService` 预加载均 0 失败，确认为非主线外部来源。
- [x] 未改 Studio UI 容器尺寸与锚点（100% 保留 Goal1 四档设备安全区），已按 `freshRun` 复位、Stop 回 Edit 并确认 0 `TASK` 前缀残留。
- 跨端真实多人限制边界：当前为单客户端 Studio 测试，真实第二名玩家收到 `Table Bonus! ... You got +$ 15!` 的跨端隔离已由服务端分支审计与单端观察者/假人分支核验覆盖；如需真实双端实测，最小场景为 Studio Local Server 2 客户端同桌触发 `perfectFive`，1 轮 5 分钟内核对触发者与桌友各仅收到 1 条准确提示。

### Exceptional Owner-Run Checks

- Phase 3 由 Owner 1 人 1 客户端试玩，15 分钟或遇阻即停。主观节奏、镜头舒适、音频疲劳与瞬时效果需本人判断。路径：手动单币 → 多币 → 特殊结果 → 连续 Auto → 同桌观察，填[反馈表](../workflows/GOAL.md#phase-3--owner-play-session)。
- 反馈维度：`Flip rhythm / cooldown` · `Heads / streak feel` · `Multi-coin excitement` · `Audio fatigue / clarity` · `Screen occlusion / coin readability` · `Table Bonus clarity`。

## Actual Changed Files

- Git 修改：`src/ReplicatedStorage/Systems/EffectSystem/{Presets.lua, init.lua}`、`src/ReplicatedStorage/Systems/MusicSystem/{Presets.lua, init.lua}`、`src/ReplicatedStorage/Systems/AnnouncementSystem/{Presets.lua, init.lua, ui.lua}`、`src/ReplicatedStorage/Systems/CoinFlipSystem/{init.lua, ui.lua}`、`docs/TASK_STATE.md`、`docs/tasks/GOAL-002.md`
- Git 新增：`docs/tasks/GOAL-002-01.md`、`docs/tasks/GOAL-002-02.md`、`docs/tasks/GOAL-002-03.md`
- Studio 变更（全部加 `Temporary Build By AI` 标记；原始快照见本会话 scratch `goal2_studio_snapshot_before.json`）：
  - `ReplicatedStorage.Systems.EffectSystem.Assets`：重建低眩光分档酒馆风 VFX `coinLandingBurst`、`streak3`、`streak5`、`streak10`、`streak20`、`bestStreak`、`hotStreakSpotlight`、`multiCoinReveal`，新增 `luckyRerollBurst` 与 `edgeStandAura`（全部复用已加载贴图，0 外部上传）。
  - `SoundService.SFX`：校准 14 项现有音效的音高/音量层次（含 `streak3/5/7/10/20` 上升音阶 `0.94→1.40` 与独立 `bestStreak`），新增 4 项复用已加载音源的专属模板 `luckyReroll`、`edgeStand`、`streakBreak`、`tableBonus`（18/18 `PreloadAsync` Success）。
- 恢复路径：按 `C → B → A` 还原对应脚本，并依据 `goal2_studio_snapshot_before.json` 恢复 `SoundService.SFX` 与 `EffectSystem.Assets` 原始属性与旧实例（删除 `Temporary Build By AI` 标记的新增实例）。

## Decisions / Deviations

- 结果决定表现。预兆不可泄露隐藏保底逻辑；Lucky Reroll / Edge Stand 严格由服务端真实 payload 驱动。
- 遗留未注册 `WeaponSystem` 中的 `1489924400` 仅定位记录、不改动旧目录（沿用 DECISIONS.md）。
- `CoinFlipSystem/init.lua` 仅修改 Perfect Five / Table Bonus 的通知路由去重，严禁修改任何结算、奖励、概率、冷却或持久化逻辑。
- **Phase 2 自审发现并已修复**：首轮 5 币实拍发现旧宽扇形左侧第 1 枚与左侧桌搭蜡烛相交；实测桌搭坐标（`lat=-1.45, rad=-0.30`）后将 2–5 币扇形校准为紧凑交错布局（5 币为前 2 后 3），实测币间净距 `+0.233` studs、距桌搭净距 `+0.310` studs，复拍确认清晰无遮挡。
- `RebirthSystem/ui.lua` 经核查已清晰区分 Coin Spread 预览/购买与首翻首秀，遵循 FRAMEWORK Rule 42 保持 0 改动。

## Handoff / Next

- **当前阶段：`commit_pending`**。Phase 3 Owner 试玩认可，外审与 `independent_ai` 独立审查全部收敛（全部条目 `Closed`）。待 Owner 提交当前工作区并回传提交哈希后，同步将 [GOAL-002](GOAL-002.md) 与子契约 [01](GOAL-002-01.md)–[03](GOAL-002-03.md) 锚定并转 `accepted`，即可移交 [GOAL-003](GOAL-003.md)。
- **Goal3 接口交接**：服务端 `observedPayload` / `FlipResolved` 已核实的权威统计与特殊事件字段（`coinCount`、`headsCount`、`tailsCount`、`roundSuccess`、`comboKey`、`comboTier`、`comboName`、`luckyCoinReroll*`、`edgeStand*`、`tableJackpotAudienceReward`、`tableJackpotRecipientCount`、`isBestStreak`、`bestStreak`、`isFake`）；所有奖励/记录依据均以服务端结算为准，客户端动画回调绝不充当结算依据。

## Review / Acceptance

- AcceptedBy: Owner（2026-12-15 Phase 3 试玩认可）+ `independent_ai` Phase 4 独立审查收敛（`Prior Item 1 [P2]`、`Prior Item 2 [P3]`、`Prior Item 3 [P3]`、`Cleanup Check`、`ReviewFocus Boundary 1–2`、`New-Bug Check` 全部 `Closed`）
- AcceptedCommit: 待 Owner 提交（`commit_pending`）
- AcceptanceDisposition: AC-1–AC-4 Pass（跨端双人实测未执行，已通过服务端分支、客户端单端模拟叠字与独立审查核验；如需双客户端补证，按最小 2 人同桌 `perfectFive` 情景 5 分钟内可复核）
- Owner-Deferred Items: None（不采纳的建议：不将 `EffectSystem` 单币/多币重写合并为一套通用引擎，遵循 FRAMEWORK Rule 42 且与外审结论一致，避免不必要回归面）
- Evidence: 见 [GOAL-002-01](GOAL-002-01.md)–[GOAL-002-03](GOAL-002-03.md)、Phase 2/4 静态检查全过、Studio Play 实测（含 `SystemMgrRegression`、`multiCoin2–5`、`edgeStand`、`perfectFive`、连续 `TableBonus` `(x 2)` 叠字与 2 次金波、`LuckyReroll+EdgeStand`、旁观者抢占补播、`Auto` 连续翻币、静音与 `effects=0`）及独立审查收敛记录。
