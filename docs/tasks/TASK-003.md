# TASK-003 · UI 排版字号修复、LoadingScreen 重构、金币同步去闪烁与开发指令替换 QA

- Status: accepted
- Priority: P1
- Source: user
- Owner / Session: Antigravity，2026-12-16
- Branch: main
- Base Commit: 6bb4034d9cfdc17c6c380de83806f4fd61a13d53
- Depends On: None
- Conflicts With: None
- AcceptanceMode: hybrid
- Risk: high（涉及经济余额推送时机调整、服务端开发指令权限边界与 `SystemMgr` 移除 `TestSystem` 注册）
- Verifier: independent_ai（已完成独立审查与二轮复核，`APPROVED`）
- ReviewFocus: 1) 开发聊天指令（`TextChatCommand` -> `PlayerServerClass.ExecuteCommand`）权限边界与参数/安全整数校验，以及 `TestSystem`/`StudioQA` 远端与入口清理完整性；2) `EcoSystem:AddResource` 延迟推送与 `CoinFlipSystem` `FlipResolved`/`BuyUpgrade`/商店路径的原子状态同步（消除金币不足闪绿且不丢外部入账）；3) `LoadingScreen` 等待入座的硬超时与 Skip 防阻塞保证，以及去 `UITextSizeConstraint` 后四档设备布局无重叠裁切。
- RequiredEnvironment: 源码与 Git；Roblox Studio MCP（Place `132442104506631` / Universe `10039340550`，Edit 修改 Studio UI 与 `StudioDeviceSimulatorService` 四档设备检查 + `screen_capture`；单客户端 Play 冒烟验证入座、翻币、指令与通知；源码与 Studio Edit DataModel 已全部同步一致）。
- RequiredContext: [UI_ARCHITECTURE](../UI_ARCHITECTURE.md)「ScreenGui Policy」「Button Contract」「AI Workflow」「Flip A Coin UI Baseline」；[FRAMEWORK](../FRAMEWORK.md) §8 Rules 25–28、40、42；[MCP_TESTING](../MCP_TESTING.md)（仅运行时验证时读取）；已核实 `src/ReplicatedStorage/configs/GameConfig.lua` 中 `GameConfig.IsPublished = false`（本任务不增删持久字段）。
- ValidationBudget: 静态/格式检查（StyLua、Selene、`framework-check`、`git diff --check`）+ Studio MCP 四档设备模拟器检查与单客户端 Play 冒烟 + 独立高风险 AI 审查。
- OwnerInteractionBudget: 15 minutes
- RuntimeRounds: 1

## Goal

一次性解决实机试玩暴露的 7 项 UI、交互、加载、状态同步与开发工具问题，使 1080P 及多端排版清晰无重叠、引导与反馈准确无闪烁、LoadingScreen 贴合暖金酒馆主题且尽量在入座后无阻塞结束，并用服务端 `TextChatCommand` 开发指令替代 `StudioQA` 面板与 `TestSystem`。

## Scope

1. **顶部提示与顶部按钮防重叠（含底部引导与 Auto 摘要避让）**：将 `StarterGui.Notifications.Box` 调整至 `AnchorPoint=(0.5, 0)`、`TopNav` 下方居中避让位置（动态 `10 + math.round(54 * hudScale)`），并同步抬高 `Overlay.GuidePrompt` 至 `-math.round(162 * hudScale)` 避让 `AutoSummaryPill`。
2. **移除 `UITextSizeConstraint` 并校准 1080P 与多端字号（回归 FRAMEWORK Rule 26）**：清除活动根（`UIRoot`、`Notifications`、`ToolTips`、`ReplicatedFirst.LoadingScreen`）全部 135 个 `UITextSizeConstraint`（含删除 `StudioQA` / `StudioQAButton` 带走的 19 个），保持 `TextWrapped = true` 与 `TextScaled = true`，并校准按钮/弹窗 `UIPadding`、`Boosts.Preview.Desc` 高度、`UpgradePanel` 文本高度与 `TopNav.ProfileButton.Label` 统一排版。
3. **修复引导 Ripple 形状与位置**：修正 `Overlay.RippleTemplate` 与 `uiController.SetGuideButton` 为 `AnchorPoint=(0.5, 0.5)`、`Position=UDim2.fromScale(0.5, 0.5)`、`ScaleType=Fit` + `UIAspectRatioConstraint(1, FitWithinMaxSize, Height)`，关闭目标按钮 `ClipsDescendants`。
4. **重设计 `ReplicatedFirst.LoadingScreen` 并无阻塞衔接自动入座**：按暖金酒馆主题全 scale 重建 `LoadingScreen`（0 `UITextSizeConstraint`）；`TableSeatSystem` 客户端在 `SeatStateChanged` 中发布 `LocalPlayer:SetAttribute("TableSeatedReady", ...)`；`LoadingScreen/Loader.lua` 在预加载与最短展示（1.6s）后优先等待入座就绪，并设 3.5s 宽限、7.5s 总硬上限与 `Skip`（`Activated`）绝不阻塞。
5. **根治 UpgradePanel 金币不足闪绿及同类提前泄露/拆包同步问题**：`EcoSystem:AddResource` 增加 `AddOneData` 返回值校验及内部可选参数 `deferClientSync`，在 `CoinFlipSystem` 翻币奖励、每日目标奖励、`BuyUpgrade`、`EcoSystem` 商店购买与 `/soft` 指令后紧跟 `SyncPlayerState`/`FlipResolved` 的路径中抑制提前单推 `ResourceUpdated`；客户端 `CoinFlipSystem/ui.lua` 将 `reward + dailyGoalReward` 打包写入 `ClientData` 原子字段 `flipCashMask`，并在落地/重生/离座时清零，`RebirthSystem/ui.lua` 与 `EcoSystem/ui.lua` 同步监听 `{ wins, "flipCashMask" }`；移除 `CoinFlipSystem:PlayerAdded` 中 `{ 0.5, 1.5, 3 }` 多余定时补发。
6. **移除 QA 功能与 QA 面板，改为服务端 `TextChatCommand` 开发指令（参考 CleanMudToGetFish）**：移除 `SystemMgr` 注册、`src/ReplicatedStorage/Systems/TestSystem/`、Studio `Windows.StudioQA` / `TopNav.StudioQAButton` 与全部 QA 代码引用；在 `PlayerSystem:Init()` 服务端注册 7 个 `TextChatCommand`（`/soft`、`/cash`、`/wins`、`/rp`、`/spread`、`/exp`、`/resetdata`）经 `PlayerServerClass.ExecuteCommand` 执行权限/边界校验与通知反馈，并移除旧 `player.Chatted` 绑定。
7. **重设计 `Windows.Rebirth` 左侧汇总栏**：重建 `Rebirth.Body.Summary` 为 `HeroCard`（RP 图标、`+X RP` 主收益、阶段文案、门槛/下级进度条）+ `StatsCard`（`CASH RESET` / `BANKED RP` 对比）+ `RuleSplit`（`ResetsCard` / `KeepsCard` 双卡）+ `ThresholdHint` + `ConfirmButton`，并同步更新 `RebirthSystem/ui.lua` 绑定。

## Out Of Scope

- 修改 `GameConfig.IsPublished`、增删持久化 schema 字段或修改核心玩法数值/概率公式。
- 清理只读禁用回滚快照 `StarterGui.Main` 或未启用遗留系统（`BackpackSystem`、`WeaponSystem` 等）。
- 修改 `docs/tasks/TASK-002.md` 或自动提交/推送 Git。
- 物理移动设备/物理手柄实操硬件验证。

## Acceptance Criteria

- [x] AC-1 Pass: 顶部提示（`Notifications.Box`）在 `iphone_7`、`iphone_17_pro`、`ipad_9th_generation`、`hd_1080` 四档模拟与实机 Play 中均与 `TopNav`、`TopLeft` 0 重叠，底部 `GuidePrompt` 与 `AutoSummaryPill` 0 重叠。
- [x] AC-2 Pass: 活动 UI 根（`UIRoot`、`Notifications`、`ToolTips`、`ReplicatedFirst.LoadingScreen`）`UITextSizeConstraint` 总数经 Edit 与 Play 实测均为 `0`；1080P 与窄屏手机截图验证字号清晰协调、无裁切溢出。
- [x] AC-3 Pass: 引导点击 Ripple 在四档模拟与实时 Play 中均实测为正圆（`aspectDiff = 0.0`）且严格居中（`centerOffset = 0.0px`）。
- [x] AC-4 Pass: 新版暖金酒馆 `LoadingScreen` 在 1080P 截图核验通过；Play 实测加载结束后 `TableSeatedReady == true` 且玩家已坐于 `Seat02`/`Seat04`，代码中硬超时（7.5s / 3.5s 宽限）与 `Skip` 保障绝不阻塞且无连接泄漏。
- [x] AC-5 Pass: 实机从 `$ 9` 起翻跨过 `$ 12` 升级阈值，全流程无 `g=true -> g=false` 闪绿；`flipCashMask` 原子遮罩覆盖 `UpgradePanel`、`TopLeft.Cash`、`GoalBar`、`RebirthButton.Badge` 与 `Collection`；外部加钱与开发指令实时刷新。
- [x] AC-6 Pass: `src/` 与 Studio 中 `TestSystem` / `StudioQA` 零残留；服务端 7 个 `TextChatCommand` 均已注册；Play 端到端实测 `/soft 999`、`+5 RP`、`/spread 2`、`/exp 150` 生效并弹通知，`/soft -5` 与 `/spread 9` 被服务端拒绝。
- [x] AC-7 Pass: `Windows.Rebirth` 左侧汇总栏在四档模拟下 `RebirthSumOverlaps = 0`，1080P 视觉截图充实均衡，Play 实时数据绑定正常。
- [x] AC-8 Pass: StyLua、Selene（0 errors / 0 warnings）、`framework-check`、`git diff --check`、四档设备模拟器核验、单客户端 Play 冒烟与独立高风险 AI 审查（含 P1/P2 修复复核）全部通过。

## Validation

稳定环境事实：macOS，基线提交 `6bb4034d9cfdc17c6c380de83806f4fd61a13d53`，Studio Place `132442104506631` / Universe `10039340550`，单客户端（Play），源码与 Studio Edit DataModel 已验证逐项同步一致。

### Required Cheap Checks

- [x] StyLua 格式检查（对 14 个改动 Luau 文件执行格式化与 `--check`）。
  - Result: Pass
  - Evidence: `--check` 零差异退出码 0。
- [x] Selene 静态检查（`--allow-warnings`，14 个改动 Luau 文件）。
  - Result: Pass
  - Evidence: `0 errors, 0 warnings, 0 parse errors`。
- [x] 框架静态检查（`python3 tools/framework/framework_tool.py framework-check`）。
  - Result: Pass
  - Evidence: `PASS`（活跃作用域 Selene clean）。
- [x] `git diff --check` 与静态残留扫描。
  - Result: Pass
  - Evidence: `git diff --check` 零空白问题；`src/` 扫描 `TestSystem|StudioQA|StudioQAButton|GetQaNotificationCount|GetQaActiveCoinCount` 为 0 命中；Studio 活动根 `UITextSizeConstraint` 为 0。

### Conditional Runtime Checks

- [x] Studio MCP `StudioDeviceSimulatorService` 四档设备边界重叠检测 + `screen_capture` 视觉核验 + `StopSimulationAsync()`。
  - Result: Pass
  - Evidence:
    - `iphone_7 (666x374, scale=0.56)`：`Notif/TopNav=false Notif/TopLeft=false Guide/Auto=false Goal/TopNav=false | Ripple=48x48(d=0.0,off=0.0px) | RebirthSumOverlaps=0`
    - `iphone_17_pro (749x381, scale=0.56)`：全 `false`，`Ripple=48x48(d=0.0,off=0.0px)`，`RebirthSumOverlaps=0`
    - `ipad_9th_generation (1079x809, scale=0.84)`：全 `false`，`Ripple=73x73(d=0.0,off=0.0px)`，`RebirthSumOverlaps=0`
    - `hd_1080 (1919x1080, scale=1.38)`：全 `false`，`Ripple=119x119(d=0.0,off=0.0px)`，`RebirthSumOverlaps=0`
    - 截图核验：`TASK003_hd1080_HUD`、`TASK003_hd1080_Rebirth`、`TASK003_hd1080_LoadingScreen`、`TASK003_iphone7_HUD` 均视觉通过（顺手对齐 `TopNav.ProfileButton.Label` 与其余按钮一致），完成后已恢复 Edit 默认状态并调用 `StopSimulationAsync()`。
- [x] Studio MCP 单客户端 Play 冒烟（初轮全链路 + P1/P2 修复后复测）。
  - Result: Pass
  - Evidence:
    - 初轮：`LoadingScreen` 结束时 `SeatedAttr=true SeatPart=Seat04/Seat02`；`LiveUITextSizeConstraints=0`；`LiveRipple=105.6x105.6(diff=0.0,off=0.0px)`；`LiveNotifOverlapTopNav=false`；从 `$ 9` 翻币跨过 `$ 12` 升级阈值全过程无闪绿（单次落地跃迁至 `$ 31`）；真实 `TextChatService` 端到端发送 `/soft 999`（`$ 206 -> $ 1205`）、`/rp 5`（`0 -> 5 RP`）、`/spread 2`（`Lv.0/4 -> Lv.2/4`）、`/exp 150` 均生效并弹通知，`/soft -5` 与 `/spread 9` 被拒绝；控制台 0 脚本错误。
    - 终轮（P1/P2 修复后）：`FinalPlaySmoke: seatedAttr=true seat=Seat02 cash=$ 9 rebirthBadge=false`，控制台 0 脚本错误，已 Stop 返回 Edit。

### Exceptional Owner-Run Checks

- None（建议 Owner 试玩 1080P 体感、LoadingScreen 入座衔接、Rebirth 左栏及 `/soft 999` 等指令后提交）。

## Actual Changed Files

Git 工作区改动（与 `git status --short` 一致）：
- `docs/MCP_TESTING.md`
- `docs/PROJECT_LOGIC.md`
- `docs/TASK_STATE.md`
- `docs/UI_ARCHITECTURE.md`
- `docs/tasks/TASK-003.md`
- `src/ReplicatedFirst/LoadingScreen/Config.lua`
- `src/ReplicatedFirst/LoadingScreen/Loader.lua`
- `src/ReplicatedStorage/Systems/CoinFlipSystem/init.lua`
- `src/ReplicatedStorage/Systems/CoinFlipSystem/ui.lua`
- `src/ReplicatedStorage/Systems/EcoSystem/init.lua`
- `src/ReplicatedStorage/Systems/EcoSystem/ui.lua`
- `src/ReplicatedStorage/Systems/EffectSystem/init.lua`
- `src/ReplicatedStorage/Systems/PlayerSystem/init.lua`
- `src/ReplicatedStorage/Systems/RebirthSystem/ui.lua`
- `src/ReplicatedStorage/Systems/SystemMgr.lua`
- `src/ReplicatedStorage/Systems/TableSeatSystem/init.lua`
- `src/ReplicatedStorage/Systems/TestSystem/Presets.lua`（已删除）
- `src/ReplicatedStorage/Systems/TestSystem/init.lua`（已删除）
- `src/ReplicatedStorage/Systems/TestSystem/ui.lua`（已删除）
- `src/ServerStorage/classes/PlayerServerClass.lua`
- `src/StarterGui/UIRuntime/uiClient.client.lua`
- `src/StarterGui/UIRuntime/uiController.lua`

Studio Place（`132442104506631`）自有实例变更（Git 不保存，已落地于当前 Place）：
- 删除 `StarterGui.UIRoot.Windows.StudioQA`、`StarterGui.UIRoot.Persistent.TopNav.StudioQAButton` 与残留 `ReplicatedStorage.Systems.TestSystem`。
- 移除 `StarterGui.UIRoot`、`StarterGui.Notifications`、`StarterGui.ToolTips`、`ReplicatedFirst.LoadingScreen` 下全部 135 个 `UITextSizeConstraint`，并校准按钮/弹窗 `UIPadding`、文本高度、`UpgradePanel` `AutoButtonColor = false`、`TopNav.ProfileButton.Label` 统一排版。
- 更新 `StarterGui.Notifications.Box`、`StarterGui.UIRoot.Overlay.GuidePrompt`、`StarterGui.UIRoot.Overlay.RippleTemplate`。
- 重建 `StarterGui.UIRoot.Windows.Rebirth.Body.Summary` 与 `ReplicatedFirst.LoadingScreen` 视觉层级。

## Decisions / Deviations

- 经核实 `src/ReplicatedStorage/configs/GameConfig.lua` 中 `GameConfig.IsPublished = false`，且本任务不涉及持久字段增删，符合 `FRAMEWORK` Rule 40。
- 正式撤销 `GOAL-001` 对 `FRAMEWORK` Rule 26 的 `UITextSizeConstraint` 偏离，全量回归 Rule 26。
- 独立高风险审查首轮指出 1 项 P1（`RebirthButton.Badge` 在硬币落地前提前读取未遮罩 `wins`）与 2 项 P2（`EcoSystem:AddResource` 未检查 `AddOneData` 返回值、`Loader.CreateFadeTween` 漏淡出 `TextLabel.BackgroundTransparency`）；已全部修复并通过独立审查代理二轮复核 `APPROVED`。
- Owner 复核提出的 3 项精简建议已采纳修复：1) `CoinFlipSystem/ui.lua` 删除 `pendingFlipRevealReward` 局部变量，统一使用 `ClientData` 的单一遮罩源 `flipCashMask`；2) `LoadingScreen/Loader.lua` 合并双 `RenderStepped` 为单 `renderConnection` 并删除空 `preloadCallback`（保留 `Humanoid.SeatPart` 兜底）；3) `PlayerServerClass.lua` 移除不可达的 `"/reset data"` 分支。
- 明确不修改（与审查建议一致）：翻币结算后服务端立即刷新 `leaderstats` 与头顶 `Streak` 文本（悬念仅做在本地 HUD，避免引入客户端回传或固定延迟导致断线/连翻状态漂移，符合 Rule 42）；保持购买/升级不包额外事务与 `syncPlayerState` 原有三路同步结构。

## Handoff / Next

- None.

## Review / Acceptance

- AcceptedBy: Owner（2026-12-17）+ 独立高风险 AI 审查（`APPROVED`）
- AcceptedCommit: a628816f9656120e2e9a9b28e693e8782714a159
- AcceptanceDisposition: accepted
- Owner-Deferred Items: None
- Evidence: 独立高风险审查代理（`91003a7a-ba76-43ce-b9af-34b39d150cf1`）二轮复核 `APPROVED` + Owner 复核精简收尾（单一 `flipCashMask`、单 `RenderStepped`、清理空回调与不可达分支）；StyLua / Selene / `framework-check` / `git diff --check` / 四档设备模拟器与截图 / 单客户端 Play 冒烟全绿。
