# TASK-004 · 移除运行时 UI 缩放与尺寸覆写，全面迁回纯 Scale 布局

- Status: commit_pending
- Priority: P1
- Source: user
- Owner / Session: Antigravity，2026-12-17
- Branch: main
- Base Commit: 2f82a8493b35038eb50f40417c8f5cbf91bf82af
- Depends On: TASK-003
- Conflicts With: None
- AcceptanceMode: ai
- Risk: medium（跨客户端 UI 控制器、系统客户端 UI 脚本与 Studio 全量活动 UI 树的布局重构，不涉及持久化、经济数值、购买流程或服务端权威变更）
- Verifier: independent_ai（已完成独立审查，`APPROVED`，0 P0 / 0 P1）
- ReviewFocus: 1) 客户端 UI 脚本零运行时 `ResponsiveScale` / 硬编码像素 `Size` / `Position` 覆写残留，且 `TopNav` 窄屏 `MoreDrawer` 折叠切换与 Roblox 顶栏安全区避让边界健壮；2) Studio 活动 UI 根纯 Scale 布局在四档设备（`iphone_7`、`iphone_17_pro`、`ipad_9th_generation`、`hd_1080`）零重叠、零越界、零截断，0 `UITextSizeConstraint`，保持 `TASK-003` 避让关系与 Ripple 正圆居中，Edit 与 Play 一致。
- RequiredEnvironment: 源码与 Git；Roblox Studio MCP（Place `132442104506631` / Universe `10039340550`，Edit 迁移 Studio UI 与 `StudioDeviceSimulatorService` 四档设备检查 + `screen_capture`；单客户端 Play 冒烟验证 Edit/Play 一致性与全交互）。
- RequiredContext: [UI_ARCHITECTURE](../UI_ARCHITECTURE.md)「ScreenGui Policy」「Button Contract」「AI Workflow」「Flip A Coin UI Baseline」；[FRAMEWORK](../FRAMEWORK.md) §8 Rules 26、28、42；[MCP_TESTING](../MCP_TESTING.md)（仅运行时验证时读取）。
- ValidationBudget: 静态/格式检查（StyLua `--check`、Selene `--allow-warnings`、`framework-check`、`git diff --check`）+ Studio MCP 四档设备模拟器几何检查与截图核验 + 单客户端 Play 冒烟 + 独立中风险 AI 审查。
- OwnerInteractionBudget: 15 minutes
- RuntimeRounds: 1

## Goal

移除运行时 `ResponsiveScale`（`UIScale`）与硬编码像素 `Size`/`Position` 覆写代码，将 Studio 全部活动 UI 统一迁移为纯 `Scale` 布局（配合 `UIAspectRatioConstraint` / `UIListLayout` / `UIGridLayout`），实现 Studio Edit 所见即所得，同时在四档设备上零重叠、零越界、零截断并严格遵守 `FRAMEWORK` §8 Rule 26、28。

## Scope

1. **清理客户端 UI 运行时布局覆写代码**：
   - 清理 `src/StarterGui/UIRuntime/uiClient.client.lua` 中的 `applyResponsiveScales`、所有 `ResponsiveScale` 运行时控制，以及对 `TopNav`、导航按钮、`MoreDrawer`、`GuidePrompt`、`Notifications.Box` 的硬编码像素 `Size`/`Position` 覆写；保留窄屏 `MoreDrawer` 入口折叠切换逻辑（启动时缓存 Studio 原始纯 Scale 按钮尺寸与 `SizeConstraint`，窄屏移入 `MoreDrawer` 使用 `UDim2.fromScale(1, 0.295)`，宽屏恢复原始布局，不硬编码像素宽度）。
   - 排查并清理其他活跃客户端 UI 脚本中的同类像素覆写：`CoinFlipSystem/ui.lua`（`refreshTopSafeClearance` 改用纯 Scale 顶栏安全区避让并监听 `TopbarInset` / `UIRoot.AbsoluteSize` / `TopNav` 子节点变化，同时按视口与 `TopNav` 左边界动态计算 `GoalBar` 水平位置，优先居中 `X = 0.50` 并在平板/宽屏平滑左移避让；`GoalBar` 不再因通知激活而隐藏；`setGoalTextLayout` 改用纯 Scale 宽度）、`EcoSystem/ui.lua`（`ActionButton` 与 `CollectionItemsPanel` 改用纯 Scale 尺寸）、`SettingSystem/ui.lua`（开关 `Knob` / `StateLabel` 改用纯 Scale 定位）、`uiController.lua`（`positionOneLineTip` 改用纯 Scale 定位与比例边距）。
   - 适配 Owner 已删除的旧 `StarterGui.Main`：移除 `uiClient.client.lua` 中的 `legacyMain` 禁用逻辑与 `Template/ui.lua` 中的 `PlayerGui:WaitForChild("Main")` 回退路径，并同步更新文档。
2. **Studio 活动 UI 全量迁回纯 Scale 布局（删除所有 `ResponsiveScale` 实例）**：
   - `StarterGui.UIRoot.Persistent.TopNav`（含 `DrawerHost.MoreDrawer`）
   - `StarterGui.UIRoot.Scene.CoinFlipHUD`（`TopLeft`、`GoalBar`、`BottomCenter`、`UpgradePanel`）
   - `StarterGui.UIRoot.Windows.{Collection, Boosts, Rebirth, Profile, Settings}`（保留 `Rebirth.Body.Summary` 纯 Scale 结构并补齐全窗体、Header、Perks、Tabs、ScrollingFrame 列表项/网格卡片等仍含 Offset 的部分）
   - `StarterGui.UIRoot.Overlay.{GuidePrompt, UnlockBanner, FirstMultiCoinBanner}`（保持 `RippleTemplate` 居中 1:1 正圆）
   - `StarterGui.Notifications`（`Box`、`Templates.Template`、`ItemsBox`）与 `StarterGui.ToolTips`（`OneLineTip`）
   - 保持 `ReplicatedFirst.LoadingScreen`（已是纯 Scale）不变；Owner 已直接删除旧 `StarterGui.Main`，本任务同步清理活跃脚本与文档中的 `Main` 引用。
3. **合规与避让约束**：
   - 活动 UI 根内禁止引入任何 `UITextSizeConstraint`（总数保持 `0`），所有响应式文本保持 `TextWrapped = true` 与 `TextScaled = true`。
   - 方形图标/关闭键/圆点使用 `SizeConstraint = RelativeYY` 或 `UIAspectRatioConstraint(1)`；居中用锚点表达；活动节点 `UIStroke` 校准为 `ScaledSize` 与对应比例 `Thickness`（`UICorner` 使用纯 Scale）。
   - 保持 `TASK-003` 已修复的避让关系：`Notifications.Box` 不与 `TopNav` / `TopLeft` 重叠，`GuidePrompt` 不与 `AutoSummaryPill` 重叠，引导 Ripple 居中 1:1 正圆。
4. **文档同步**：同步更新 `docs/UI_ARCHITECTURE.md`、`docs/PROJECT_LOGIC.md` 中关于纯 Scale 布局与 `uiClient.client.lua` 职责的描述。

## Out Of Scope

- 修改任何玩法逻辑、经济数值、存档 schema、开发指令或服务端权威逻辑。
- 修改或删除 `ReplicatedFirst.LoadingScreen` 或未注册遗留系统脚本/模板。
- 自动 commit 或 push Git（留待 Owner 确认提交）。

## Acceptance Criteria

- [x] AC-1 Pass: `src/StarterGui/UIRuntime/uiClient.client.lua` 已彻底移除 `applyResponsiveScales`、所有 `ResponsiveScale` 引用以及 `TopNav`/按钮/`MoreDrawer`/`GuidePrompt`/`Notifications.Box` 的硬编码像素 `Size`/`Position` 覆写；其他活跃客户端 UI 脚本（`CoinFlipSystem/ui.lua`、`EcoSystem/ui.lua`、`SettingSystem/ui.lua`、`uiController.lua`）均已消除像素 Offset 布局写入，并保留窄屏 `MoreDrawer` 折叠切换与纯 Scale Roblox 顶栏安全区避让。
- [x] AC-2 Pass: Studio 活动 UI 根（`UIRoot` 全部子树、`Notifications.Box` / `Templates.Template` / `ItemsBox`、`ToolTips.OneLineTip`）无 `ResponsiveScale` 实例、活动布局 `Size`/`Position`/`UIPadding`/`UIListLayout`/`UIGridLayout`/`UICorner` 均为纯 Scale（Offset = 0）、`UIStroke` 为 `ScaledSize`、活动 `UITextSizeConstraint` 总数为 `0`，所有响应式文本保持 `TextScaled = true` 且 `TextWrapped = true`。
- [x] AC-3 Pass: `StudioDeviceSimulatorService` 四档设备（`iphone_7`、`iphone_17_pro`、`ipad_9th_generation`、`hd_1080`）自动化几何检查证明 HUD、`Notifications.Box`、`GuidePrompt`、`AutoSummaryPill`、`MoreDrawer` 与五大窗口零重叠、零越界、零截断，引导 Ripple 居中 1:1 正圆（`d = 0.0, off = 0.0`）；`screen_capture` 视觉核验通过（顺手微调 `TopNav` 按钮图文间距并二次复核通过），完成后已调用 `StopSimulationAsync()` 并恢复 Edit 默认可见状态。
- [x] AC-4 Pass: 单客户端 Play 冒烟测试验证 Edit 与 Play 布局一致、控制台 0 脚本错误，HUD、窄屏 `MoreDrawer` 折叠/展开/还原、五大弹窗、通知避让、Tooltip 与引导光环均正常。
- [x] AC-5 Pass: 静态检查（StyLua `--check`、Selene `--allow-warnings`、`python3 tools/framework/framework_tool.py framework-check`、`git diff --check`）、文档同步（`docs/UI_ARCHITECTURE.md`、`docs/PROJECT_LOGIC.md`）与独立中风险 AI 审查（初轮与增量复核均 `APPROVED`）全部通过；`ReplicatedFirst.LoadingScreen` 未被改动，活跃脚本与文档中已无 `StarterGui.Main` 残留。

## Validation

稳定环境事实：macOS，基线提交 `2f82a8493b35038eb50f40417c8f5cbf91bf82af`，Studio Place `132442104506631` / Universe `10039340550`，单客户端（Play），源码与 Studio Edit DataModel 通过 Rojo 实时同步（修改前后均已通过 MCP 验证 `StarterGui.UIRuntime.uiClient` 源码同步一致）。

### Required Cheap Checks

- [x] StyLua `--check`（6 个改动 Luau 文件）。
  - Result: Pass
  - Evidence: `STYLUA_EXIT=0`（零格式差异）。
- [x] Selene `--allow-warnings`（6 个改动 Luau 文件）。
  - Result: Pass
  - Evidence: `0 errors, 0 warnings, 0 parse errors`。
- [x] `python3 tools/framework/framework_tool.py framework-check`。
  - Result: Pass
  - Evidence: `PASS`（活跃作用域 Selene clean）。
- [x] `git diff --check` 与活跃客户端脚本静态残留扫描。
  - Result: Pass
  - Evidence: `git diff --check` 退出码 0；全活跃系统与 `UIRuntime` 扫描 0 项 `ResponsiveScale` / `applyResponsiveScales` / `UDim2.fromOffset` / 像素布局覆写残留。

### Conditional Runtime Checks

- [x] Studio MCP `StudioDeviceSimulatorService` 四档设备（`iphone_7`、`iphone_17_pro`、`ipad_9th_generation`、`hd_1080`）几何边界/重叠检测 + `screen_capture` 视觉核验 + `StopSimulationAsync()` 与 Edit 状态恢复。
  - Result: Pass
  - Evidence:
    - 初轮含五大窗口与 HUD 全检 + 终轮微调 `TopNav` 按钮图文间距后复核均 `ALL_PASS`：
      - `iphone_7 (666x374, narrow=true)`：`issues=0 [] | Ripple=41.6x41.6(d=0.0,off=0.0) | NotifY=34 TopNavBot=29 TopLeftR=163 NotifL=219`
      - `iphone_17_pro (749x381, narrow=true)`：`issues=0 [] | Ripple=42.3x42.3(d=0.0,off=0.0) | NotifY=35 TopNavBot=29 TopLeftR=167 NotifL=258`
      - `ipad_9th_generation (1079x809, narrow=true)`：`issues=0 [] | Ripple=77.5x77.5(d=0.0,off=0.0) | NotifY=74 TopNavBot=62 TopLeftR=293 NotifL=334`
      - `hd_1080 (1919x1080, narrow=false)`：`issues=0 [] | Ripple=120.0x120.0(d=0.0,off=0.0) | NotifY=99 TopNavBot=83 TopLeftR=472 NotifL=629`
    - 截图核验：`TASK004_hd1080_HUD`、`TASK004_hd1080_Collection`、`TASK004_hd1080_Rebirth`、`TASK004_hd1080_Profile`、`TASK004_hd1080_Settings`、`TASK004_hd1080_Boosts`、`TASK004_iphone7_HUD`、`TASK004_iphone17pro_HUD_v2`、`TASK004_ipad_HUD` 均视觉通过。
    - 清理复核：`leftovers=0 | RespScale=0 | UITextSizeConst=0(LS=0) | MainEnabled=false | winsVis=0 | MoreBtnVis=false | MoreDrawerVis=false | GuideVis=false | AutoPillVis=false | MaskVis=false | BackdropVis=false`，已调用 `StopSimulationAsync()`。
- [x] Studio MCP 单客户端 Play 冒烟测试（Edit/Play 布局一致性、控制台 0 报错、窗口/抽屉/提示/Tooltip/引导交互验证）。
  - Result: Pass
  - Evidence:
    - `Init: seated=true | vp=1192x498 | RespScale=0 | TextSizeConst=0 | MainEnabled=false | RuntimeOffsetViolations=0 []`
    - `LiveRipple on FlipButton: 22.7x22.7 (d=0.00, off=0.00)`
    - `Collection (cards=12, firstCard=80x93, canvasY=292)`、`Boosts (cards=11, firstCard=103x112)`、`Rebirth (perk1H=66)`、`Profile (dailyRows=3, achRows=5, recordsCanvasY=285)`、`Settings (knobOffset=0/0, before=0.79, after=0.21)` 全部正常开关与渲染。
    - `Notification: spawned=true hitTopNav=false hitTopLeft=false`；补充复测（移除 `StarterGui.Main` 引用、取消通知隐藏 `GoalBar` 及 `GoalBar` 顶部动态居中后）：`NoMainInPlayerGui=true | ToastActive=true | GoalBarVisibleDuringToast=true`，四档 Play 实测 `GoalBar.Position.X.Scale` 为 `iphone_7 = 0.500`、`iphone_17_pro = 0.500`、`ipad_9th_generation = 0.459`、`hd_1080 = 0.401`（全档 `hitNav=false hitNotif=false hitTL=false goalVis=true`，`TASK004_Play_iphone7_GoalAndNotif` 截图核验通过）；`ActiveOneLineTip: Sz=(0.250,0, 0.056,0) PosOffset=(0,0)`；`LiveNarrowMoreDrawer: moreVis=true inDrawer=true open=true wideRestored=true`。
    - `TASK004_Play_HUD` 与 `TASK004_Play_iphone7_GoalAndNotif` 截图确认 Edit 与 Play 视觉一致；`get_console_output` 0 脚本报错，已调用 `StopSimulationAsync()` 并 Stop 返回 Edit。

### Exceptional Owner-Run Checks

- None.

## Actual Changed Files

Git 工作区改动（与 `git status --short` 一致）：
- `docs/PROJECT_LOGIC.md`
- `docs/TASK_STATE.md`
- `docs/UI_ARCHITECTURE.md`
- `docs/tasks/TASK-004.md`
- `src/ReplicatedStorage/Systems/CoinFlipSystem/ui.lua`
- `src/ReplicatedStorage/Systems/EcoSystem/ui.lua`
- `src/ReplicatedStorage/Systems/SettingSystem/ui.lua`
- `src/ReplicatedStorage/Systems/Template/ui.lua`
- `src/StarterGui/UIRuntime/uiClient.client.lua`
- `src/StarterGui/UIRuntime/uiController.lua`

Studio Place（`132442104506631`）自有实例变更（Git 不保存，已落地于当前 Place）：
- 移除活动 UI 根内全部 `ResponsiveScale`（`UIScale`）实例；将 `StarterGui.UIRoot.Persistent.TopNav`（含 `DrawerHost.MoreDrawer`）、`StarterGui.UIRoot.Scene.CoinFlipHUD`（`TopLeft`、`GoalBar`、`BottomCenter`、`UpgradePanel`）、`StarterGui.UIRoot.Windows.{Collection, Boosts, Rebirth, Profile, Settings}`、`StarterGui.UIRoot.Overlay.{GuidePrompt, UnlockBanner, FirstMultiCoinBanner}`、`StarterGui.Notifications.{Box, Templates.Template, ItemsBox}` 与 `StarterGui.ToolTips.OneLineTip` 全量迁回纯 Scale 布局（含 `UIAspectRatioConstraint`、`SizeConstraint = RelativeYY/RelativeXX`、`UICorner` 纯 Scale 与 `UIStroke.StrokeSizingMode = ScaledSize`，并清理重复 `UICorner` 实例）；保持 `ReplicatedFirst.LoadingScreen` 未改动；Owner 已从 Studio Place 删除旧 `StarterGui.Main`。

## Decisions / Deviations

- 为保证 4:3（iPad）、16:9（1080P/iPhone 7）与超宽刘海屏（iPhone 17 Pro）下各面板与弹窗保持统一纵横比且不拉伸裁切，所有顶层窗口与 HUD 区块在纯 Scale 尺寸基础上配合 `UIAspectRatioConstraint(FitWithinMaxSize)`；`ScrollingFrame` 内的 `UIGridLayout` 使用子 `UIAspectRatioConstraint(ScaleWithParentSize, DominantAxis = Width)`，`UIListLayout` 行项使用 `SizeConstraint = RelativeXX`，确保 `AutomaticCanvasSize = Y` 在任意分辨率下等比缩放且滚动正常。
- 按 Owner 补充要求完成两项收尾调整并经增量独立审查通过：1) Owner 删除 Studio `StarterGui.Main` 后，清理 `uiClient.client.lua`、`Template/ui.lua` 与文档中的 `Main` 残留引用（未注册遗留系统目录保持不动）；2) 解除 `GoalBar` 与通知的互斥隐藏，并在 `CoinFlipSystem/ui.lua` `refreshTopSafeClearance()` 中按 `TopbarInset` 与 `TopNav` 实际左边界动态以纯 Scale 居中/避让对齐 `GoalBar`（手机端居中 `X = 0.500`，iPad/桌面端自动左移留白）。
- 针对后续代码审查意见的处置：1) **接受并修复**：`scheduleTopLayoutRefresh()` 改为单次合并 `task.defer`（去除冗余同步+defer 双算），并在遍历 `TopNav` 子按钮时增加 `child.AbsoluteSize.X > 0` 防护；2) **不接受 P3（`MoreDrawer` 溢出）**：Studio 实测 `UIPadding` 已先收缩子级内部布局区域（`iphone_7` 下 `marginL=3.9 / marginR=3.9 / marginT=3.9 / marginB=4.9`，`hd_1080` 下 `marginL=11.4 / marginR=11.4 / marginT=11.2 / marginB=14.2`），零溢出；3) **不接受 P2（将 `UIRoot` 改为 `CoreUISafeInsets` 或整体下移 `TopNav`/`GoalBar`）**：`CoreUISafeInsets` 是在 `DeviceSafeInsets` 基础上再扣除约 58px 顶栏高度，会吃掉 `374px` 手机约 15.5% 竖向视野且偏离 `UI_ARCHITECTURE.md` 的 `DeviceSafeInsets` 规范；Play 四档实测 `GuiService.TopbarInset` 均为 `Min=(208,0), Max=(viewportX,58)`，核心控件仅占左上 `0..208px`，`GoalBar` 与 `TopNav` 均已位于开放顶栏空闲带中无遮挡，保持 `DeviceSafeInsets` 并仅将左上 `TopLeft` 推至 `TopbarInset.Max.Y` 下方更合理。
- 独立审查提出 2 条非阻塞 P2 备注（`uiClient` 依赖 Studio Edit 初始按钮位于 `TopNav`；竖屏刘海下 `refreshTopSafeClearance` 会偏保守增加 `AbsolutePosition.Y` 缓冲），当前项目锁横屏（`LandscapeSensor`）且 Studio Edit 初始结构已核验干净，无需额外防御复杂度（Rule 42）。

## Handoff / Next

- 待 Owner 复核并在满意后提交 Git（随后将 `TASK-004` 迁入 `accepted` 并回填提交锚点）。

## Review / Acceptance

- AcceptedBy: Pending owner commit anchor (Independent AI Verifier: `APPROVED`, 2026-12-17)
- AcceptedCommit: Pending owner commit
- AcceptanceDisposition: Pending owner commit
- Owner-Deferred Items: None
- Evidence: 见上方 Validation、四档模拟设备几何/截图证据、Play 冒烟证据与独立中风险 AI 审查（`APPROVED`，0 P0 / 0 P1）。
