# TASK-001 全量框架升级与项目现代化迁移

- Status: accepted
- Priority: P0
- Source: user
- Owner / Session: Antigravity (2026-12-14)
- Branch: main
- Base Commit: 3609ba91f3b71e33a21e6e06c1c4df7770eece1b
- Depends On: None
- Conflicts With: None
- AcceptanceMode: hybrid
- Risk: high (shared SystemMgr lifecycle, persistence engine ProfileService -> ProfileStore, remote allowlist contract, monetization receipt path)
- Verifier: independent_ai
- ReviewFocus: SystemMgr 5.4 startup/client-lifecycle/remote allowlist & `Util.ResolveRequestingPlayer` boundaries; ProfileStore `DataManager` / `PlayerServerClass` / `EcoSystem` ProcessReceipt persistence & idempotency boundaries; zero CleanMud business/secret leakage.
- RequiredEnvironment: source + offline static checks (framework_tool / selene / stylua / unittest); Flip A Coin Roblox Studio runtime verification deferred while only Mud Fishing Studio instance is open.
- RequiredContext: `docs/FRAMEWORK.md` §§2–5, §8 rules 1–44; `docs/UI_ARCHITECTURE.md`; `src/ReplicatedStorage/configs/GameConfig.lua` (`IsPublished = false`).
- ValidationBudget: one pass of each cheap-check family + portable tool unittest + Rojo check if mappings change; Studio runtime checks contingent on Flip A Coin Studio instance availability.
- OwnerInteractionBudget: 15 minutes
- RuntimeRounds: 1

## Goal

将 Flip A Coin 的运行时框架、网络通信、数据持久化、通用基础设施、活跃系统标准化、UI 控制器、数据分析、商业化基础设施、测试与调试工具链以及开发治理文档体系全量升级至 CleanMudToGetFish 所使用的 SystemMgr 5.4 标准，同时完整保留 Flip A Coin 的全部游戏玩法、经济参数、Studio 资产与业务行为。

## Scope

- 第一阶段：完成 Flip A Coin 与 CleanMudToGetFish 差异审计（A–F 分类）。
- 第二阶段：升级治理规则、工作流、任务模板、项目文档体系并归档旧任务队列。
- 第三阶段：升级运行时核心（`server.server.lua`、`client.client.lua`、`SystemMgr.lua`、`ClientData.lua`、`ProfileStore.lua`、`DataManager.lua`、`PlayerServerClass.lua`、`GameConfig.lua`、`Types.lua`、`Util.lua`、`RateLimit.lua`、`ModelModule.lua`、`TableModule.lua`、`Localization.lua`、`AnalyticsQueue.lua`、`GameAnalyticsBridge.lua`、`gameanalytics-sdk`、`PlayerLeaderstats.lua`、`BillboardManager.lua`、`StudioTestBridge.lua`、`SystemMgrRegression`、`Systems/Template`、`uiController.lua`），并标准化全部 18 个活跃系统（17 个生产活跃系统 + Studio-only `TestSystem`）。
- 第四阶段：对齐工程配置与通用工具链（`aftman.toml`、`selene.toml`、`stylua.toml`、`.gitignore`、`tools/framework/`、`tools/luneTests/`、`tools/products/`、`tools/analytics/`、`tools/tests/`）。
- 第五阶段：清理确认无运行依赖且无 Studio 资产依赖的旧框架与纯脚本遗留系统。
- 第六阶段：执行全量静态验证、离线测试并记录剩余 Studio 人工验证项。

## Out Of Scope

- 不修改参考项目 `/Users/magicalhailuo/Desktop/Roblox/CleanMudToGetFish`。
- 不引入 CleanMudToGetFish 的任何捕鱼、清泥、住宅、鱼塘、工具、图鉴、世界等专属玩法或密钥/线上 ID/分析报告。
- 不改变 Flip A Coin 现有经济公式、概率、平衡参数、商品 ID、商品价格与核心玩法设计。
- 不修改 Flip A Coin 的 Studio 场景、视觉 UI 布局或删除含潜在 Studio 资产的目录。
- 不执行 `git commit`、`git push`、发布游戏或操作线上 Open Cloud / Creator Dashboard API。

## Phase 1 差异审计清单（A–F 分类）

> 发布状态核查（FRAMEWORK 规则 40）：Flip A Coin 原 `GameConfig.lua` 尚未定义 `IsPublished`，项目所有者明确告知尚未正式上线，按新框架规则新增 `GameConfig.IsPublished = false`（不复制 CleanMud 的 `true`）。未上线项目不引入假想历史正式玩家迁移层，保留全部现有业务字段。

### A. 可直接迁移的通用框架与工具
- 治理与规则快照（21 个 CentralRules 受管文件）：`AGENTS.md`（保留 FlipACoin project-local）、`CLAUDE.md`、`.rules-sync.json`、`.cursor/rules/*.mdc`、`docs/FRAMEWORK.md`（v5.4）、`docs/UI_ARCHITECTURE.md`（保留 FlipACoin project-local）、`docs/tasks/TASK_TEMPLATE.md`、`docs/workflows/*.md`、`tools/framework/framework_tool.py`。
- 运行时通用核心：`src/ReplicatedStorage/Systems/ClientData.lua`、`src/ReplicatedStorage/configs/Types.lua`、`src/ReplicatedStorage/modules/RateLimit.lua`、`src/ReplicatedStorage/modules/ModelModule.lua`、`src/ReplicatedStorage/modules/Localization.lua`、`src/ReplicatedStorage/Systems/Template/{init,ui,Presets}.lua`。
- 持久化第三方库：`src/ServerStorage/libs/ProfileStore.lua`（替换旧 `ProfileService.lua`）。
- 测试与回归框架：`src/ReplicatedStorage/Systems/StudioTestBridge.lua`（兼容 `UIRuntime` 与 FlipACoin `Main` 路径）、`src/ServerStorage/tests/SystemMgrRegression.lua`、`src/StarterPlayer/StarterPlayerScripts/SystemMgrRegressionClient.client.lua`。
- 数据分析 SDK 与队列底座：`src/ServerStorage/modules/GameAnalyticsBridge.lua`、`src/ServerStorage/modules/gameanalytics-sdk/`、`src/ServerScriptService/analytics.server.lua`（注释模板，无任何密钥）。
- 工程配置与可复用脚本：`stylua.toml`、`.gitignore`、`selene.toml`（增加 `gameanalytics-sdk` 排除与 `if_same_then_else`）、`aftman.toml`（启用 `wally`）、`tools/luneTests/{harness.luau,run.luau,README.md}`、`tools/products/{create_product.py,update_prices.py,update_products.py,rename_unused_products.py,README.md}`、`tools/analytics/{query_metrics.py,OPEN_CLOUD_ANALYTICS.md}`、`tools/tests/test_portable_tools.py`。

### B. 保留 FlipACoin 业务逻辑并合并的混合模块
- `src/ReplicatedStorage/Systems/SystemMgr.lua`：采用 CleanMud 5.4 全套机制（`localOnlyMethods` + `RemoteMethods` 强制校验、串行确定性初始化、`Start()` 状态机与 `AwaitStart`/`SetErrorReporter`、客户端 `RunClientPlayerAdded` 协调、服务端 `PlayerAdded` 取消与 `PlayerRemoving` 顺序），保留 FlipACoin 的 17 个生产系统 + Studio-only `TestSystem` 注册表与 `LoadOrder = { "PlayerSystem", "CharacterSystem" }`。
- `src/ServerScriptService/server.server.lua` & `src/StarterPlayer/StarterPlayerScripts/client.client.lua`：升级 `assert(SystemMgr.Start())` 及 Studio-only `StudioTestBridge.Install()` / `SystemMgrRegression.Install()`，保留 FlipACoin 的 `GlobalDataModule`、`BillboardManager`、`FirstPersonCamera.Start()` 与 Studio `TestSystem.ui`。
- `src/ServerStorage/modules/DataManager.lua`：迁移到 `ProfileStore` 会话模型（`StartSessionAsync`、`OnLastSave`/`OnSessionEnd`、原子 `SetPlayerDataTable`、`ConfirmReceiptSaved`、`ResetPlayerData` 安全延迟重置），使用 `"FlipACoinPlayerData_v1"`，移除 CleanMud 鱼类 v4 迁移逻辑。
- `src/ServerStorage/classes/PlayerServerClass.lua`：升级 `Util.IsPlayerActive` 检查、`PlayerRemoving` 清理、`SetDataTable`、`ConfirmReceiptSaved`、联动 `PlayerLeaderstats.Update` 与 `TextChatCommand` 兼容，保留 FlipACoin `AddOneData`/`LogOnboarding`/`IsVip` 与 `/reset data`、`/wins`、`/exp` 开发者指令。
- `src/ServerStorage/modules/PlayerLeaderstats.lua`：复用通用模块形状，映射到 FlipACoin 既有 `Cash`（`dataKey.wins`）。
- `src/ServerStorage/modules/BillboardManager.lua`：保留 FlipACoin `Workspace.RankingList`（`wins` / `cardPackOpened`）布局与 `initBillboard` / `savePlayerRankData` 接口，同时吸收新框架 `IsStudio and GameConfig.IsPublished` 隔离与整数边界防护。
- `src/ServerStorage/modules/AnalyticsQueue.lua`：复用双通道（同步直发 + 动态限速队列）与 `BuildCustomFields`，将默认资源币种与 `ResolveEconomyTransactionType` 适配为 FlipACoin `wins` 经济流水原因码，且保持非 Studio 发送隔离。
- `src/ReplicatedStorage/modules/Util.lua`：保留 FlipACoin 全部现有工具函数，合并 `PlayerRemovingAttribute`、`IsPlayerActive`、`ResolveRequestingPlayer`、`getMonthNumberOfYear`、`getDayNumberOfYear`、`TimeUntilNextDay`、`FormatCountDownDHMS`、`FormatNumber`（floor 防进位）及色彩工具。
- `src/ReplicatedStorage/configs/GameConfig.lua`：保留 FlipACoin 全部配置（`UniverseId`、`GroupId`、`DevIds`、`Badges`、`FlipACoin` 数值表），新增 `GameConfig.IsPublished = false`。
- `src/ReplicatedStorage/configs/Keys.lua`、`DefaultData.lua`、`DebugData.lua`：保留 FlipACoin 全部现有业务字段，补充持久化 `processedReceipts`（用于 `ProfileStore` 幂等发货确认），保持五处联动一致。
- `src/StarterGui/Main/uiController.lua`：保留 FlipACoin 现有 `StarterGui.Main` 面板、单频道优先级通知、手柄二维导航/肩键切页/滚动跟随、新手引导 `MaskFrame` + ripple、`SetOneLineTip` 与 `GetQaNotificationCount`，合并 CleanMud 新版 Controller 契约（`BindButton`、`RegisterView`/`UnregisterView`、`OpenWindow`/`CloseWindow`、`HasOpenWindow`/`GetOpenWindowId`/`OnWindowStateChanged`、`SetAudioAdapter`/`SetBackpackAdapter`）与弱连接安全断开。
- `src/ReplicatedStorage/Systems/EcoSystem/init.lua`：移除死代码中的未注册 simulator 系统分支（Pet/Spin/Event/Season/Card/House/Backpack），升级 `ProcessReceipt` 对齐 CleanMud 的 `ProfileStore` 单源原子落盘契约（移除独立 `PurchaseHistory` DataStore，重登等待会话加载，仅在 `ConfirmReceiptSaved` 确认 `LastSavedData.processedReceipts` 持久化后才返回 `PurchaseGranted`）与 `GetProductInfoAsync` 价格读取重试缓存，保留全部 `flipACoin` 商品、GamePass、Shop/Inventory 购买装备逻辑与 ID。
- `src/ReplicatedStorage/Systems/AnalyticsSystem/init.lua`：接入 `AnalyticsQueue` 发送封装与 `Util.ResolveRequestingPlayer`，保留全部 FlipACoin 自定义事件、会话追踪与购买三阶段漏斗。
- `src/ReplicatedStorage/Systems/PlayerSystem/init.lua` & `ui.lua`：服务端引入 `InitializePlayer` 推送初始数据并驱动客户端 `ClientData.InitData` + `SystemMgr.RunClientPlayerAdded`；清理 `ui.lua` 未使用的 `DoorSystem` 引用并用 `ClientData:ObserveKeys` 替换轮询循环；保留 `leaderstats`、`AddExp`、`UpdatePlayerHeadGui`。

### C. CleanMudToGetFish 专属逻辑（不迁移）
- 玩法系统：`FishSystem`、`PondSystem`、`MudToolSystem`、`HouseSystem`、`SellSystem`、`OnboardingSystem`、`DailyQuestSystem`、`GroupRewardSystem`、`RestartNoticeSystem`、`UpgradeSystem`、`WorldDockSystem`、`AuraSystem`、`BattleSystem`、`HalloweenSystem`、`MuseumSystem`、`SkillSystem`、`SpeedSystem`、`StrengthSystem`、`SwordSystem`、`TravelSystem`、`WeatherSystem`（鱼类变异）等。
- 专属模块与配置：`ProgressionAnalytics.lua`（捕鱼 12 步漏斗）、`TikTokConfig.lua`、`LeaderboardStore.lua`（BattleContribution 专属）、`MatchActor.lua`（AI 竞技场）、`LocalizationStrings.lua`（捕鱼文案）、`ExcelConfig/Bossconfig.lua`、CleanMud 专属 `ServerStorage/tests/*Regression.lua`、`tools/studio/*.lua`、`tools/analytics/reports/`、`tools/analytics/raw_*.json`、`tools/products/{product_catalog,created_products,product_update_results}.json`、`tools/keys/*`、`docs/ideas/Drain-A-Pond.md`、`prompt.md`。

### D. FlipACoin 专属逻辑（保留并适配 SystemMgr 5.4）
- 17 个生产活跃系统 + Studio-only `TestSystem` 全部保留业务逻辑并升级到 `localOnlyMethods` + 显式 `RemoteMethods` + `Util.ResolveRequestingPlayer` + `Util.IsPlayerActive` + `ClientData:ApplyPatch` + `CharacterAdded` 延迟 UI 初始化（§4.3 / rule 43）与 `SystemMgr.RunClientPlayerAdded` 客户端生命周期：
  - `AnimateSystem`、`AnalyticsSystem`、`AnnouncementSystem`、`BuffSystem`、`CharacterSystem`、`CoinFlipSystem`（含 `Modules/Onboarding.lua`）、`DecorationSystem`、`EcoSystem`、`EffectSystem`、`FakePlayerSystem`、`GuiSystem`、`MusicSystem`、`PlayerSystem`、`PotionSystem`、`RebirthSystem`、`SettingSystem`、`TableSeatSystem`、`TestSystem`。
- 保留 `ReplicatedFirst/Loading.client.lua` + `LoadingScreen/`、`StarterPlayerScripts/Modules/FirstPersonCamera.lua`、`StarterCharacterScripts/char.client.lua`、`ExcelConfig/PlayerLevel.lua`、`tools/upload_flipacoin_textures.mjs`、`Excels/`、`assets/`、`textures/`、`backup.rbxl` 及所有上线调研/QA 历史文档。

### E. 确认废弃且安全清理的历史代码
- 旧框架废弃文件：`src/ReplicatedStorage/Systems/SystemMgr Fail.lua`、`src/ReplicatedStorage/Systems/BaseSystem.lua`、`src/ServerStorage/libs/ProfileService.lua`、`src/ReplicatedStorage/modules/GAModule/`、`tools/rules/Sync-Rules.ps1`。
- 无引用旧战斗/锻造模块：`src/ReplicatedStorage/modules/WeaponAttributeEngine.lua`、`src/ReplicatedStorage/configs/WeaponAttributes.lua`。
- 确认无运行依赖且无 Studio `Assets/` 的 11 个未注册纯脚本旧系统目录：`BoxSystem`、`DailySystem`、`DoorSystem`、`EventSystem`、`FreeRewardSystem`、`GiftSystem`、`NPCSystem`、`SeasonSystem`、`SiteSystem`、`SpinSystem`、`TradeSystem`。
- 暂保留待 Studio 确认（含 `Assets/init.meta.json` 的 7 个未注册旧系统）：`BackpackSystem`、`DropSystem`、`PetSystem`、`QuestSystem`、`TrailSystem`、`WeaponSystem`、`WeatherSystem`（未在 `SystemMgr` 注册，待在 FlipACoin Studio 确认无资产依赖后再清理）。

### F. 需 Studio 配合的资产或实例结构变更
- 当前打开的 Roblox Studio 实例为 `Mud Fishing (placeId: 74316050244110)`（参考项目），Flip A Coin Place 未打开，故本次不修改任何 Studio Place。
- 若未来希望将 Flip A Coin 视觉 UI 从 `StarterGui.Main` 全面重组为 `StarterGui.{UIRoot/{Persistent,Scene,Windows,Overlay}, UIFullscreen, UIRuntime}`，需在 Flip A Coin Studio 中迁移 UI 实例树并同步更新 `default.project.json` 与各系统 `ui.lua` 路径（当前通过原地升级 `StarterGui/Main/uiController.lua` 与 `StudioTestBridge` 双路径兼容实现零破坏升级）。
- `Packages/` 当前保留 FlipACoin 已有 `topbarplus@3.3.1`、`satchel@1.4.0`、`SimpleDialogue@0.2.1`；如需升级到 `topbarplus@3.5.0` / `satchel@1.4.1`，可在需要时运行 `wally install` 并验证 TopbarPlus 图标渲染。

## Acceptance Criteria

- [x] AC-1: 治理规则与文档体系升级至 CentralRules/CleanMud 最新基线，`python3 tools/framework/framework_tool.py check` 全部 `in-sync`，旧 `TASK_STATE.md` 完整归档至 `docs/archive/`。
- [x] AC-2: 运行时核心（`SystemMgr` 5.4、`ClientData`、`ProfileStore` `DataManager`、`PlayerServerClass`、`Util`、`RateLimit`、`GameConfig.IsPublished = false`、`StudioTestBridge`、`SystemMgrRegression`）与全部 18 个活跃系统完成显式 `RemoteMethods` / `localOnlyMethods` / `Util.ResolveRequestingPlayer` / 客户端生命周期迁移，无新旧通信并行。
- [x] AC-3: 通用基础设施（`AnalyticsQueue`、`GameAnalyticsBridge`、`PlayerLeaderstats`、`BillboardManager`、`uiController` 契约、`Systems/Template`）与便携工程工具链（`tools/framework`、`tools/luneTests`、`tools/products`、`tools/analytics`、`tools/tests`）完成迁移并移除确认安全的遗留代码。
- [x] AC-4: `python3 tools/framework/framework_tool.py framework-check`、`selene --allow-warnings`、`python3 -m unittest discover -s tools/tests -p "test_portable_tools.py" -v`、`git diff --check`、残留参考项目业务/密钥扫描全部通过。
- [ ] AC-5: Flip A Coin Studio 运行时验证清单（16 项）— **Owner-Deferred**（独立 AI 已连接正确 Flip A Coin Studio 复核 6 个核心模块源码一致性、7 个 Developer Product ID 与 4 个 Game Pass ID 匹配及修复后的 `ProfileStore` 发货持久化确认；完整 Play 实测、真实购买测试与遗留资源警告清理由项目所有者确认延后至后续独立任务，先建立新框架基线提交）。

## Validation

### Required Cheap Checks

- [x] `python3 tools/framework/framework_tool.py check`
  - Result: Pass
  - Evidence: `21/21` 受管文件全部 `[in-sync]`，baseline `883a84a73de92d8309946fe7b50852027d97ca24`，`Rules are in sync with ../CentralRules`。
- [x] `python3 tools/framework/framework_tool.py framework-check`（内含 `selene --allow-warnings` 与结构检查）
  - Result: Pass
  - Evidence: `[format] selene clean (errors gate; warnings allowed)`，`PASS (informational findings above)`（仅输出 7 个暂留未注册资产目录、`Template`/`TestSystem` 的 `[registry/INFO]`，及非活跃 `WeaponSystem/Libraries/SpringService.lua` 和 `stylua` 建议提示，0 errors）。
- [x] `python3 -m unittest discover -s tools/tests -p "test_portable_tools.py" -v`
  - Result: Pass
  - Evidence: `Ran 19 tests ... OK`；另执行 `python3 tools/analytics/query_metrics.py --universe-id 8561877500 --start 2026-12-07T00:00:00Z --end 2026-12-14T00:00:00Z --funnel FUNNEL_TYPE_ONBOARDING --dry-run` 通过（离线 JSON 查询计划）。
- [x] `git diff --check` & 静态依赖/远端契约/残留扫描
  - Result: Pass
  - Evidence: `git diff --check` exit 0；115 个活跃文件深度审计 0 远端方向不匹配、0 残留旧 `whiteList`/`Client:PlayerAdded`/`SetOneData`/`ReleaseProfile`/`RemoveIns`/`GAModule`/`SystemMgrRuntime`、58/58 `Keys.DataKey` 与 `DefaultData` 一致、0 循环 require、0 CleanMud 业务/ID/密钥残留；参考项目 `CleanMudToGetFish` `git status` 为 0 改动；未修改 `default.project.json`，依规则未跑 `rojo build`。
- [ ] `lune run tools/luneTests/run.luau`（新增 `tools/luneTests/specs/coinflip_presets.spec.luau`）
  - Result: Not Verified
  - Evidence: 本机未安装 `lune` 二进制（安装后可执行离线 spec 验证）。

### Conditional Runtime Checks（Not Verified — 待打开 Flip A Coin Studio 后执行）

当前通过 `list_roblox_studios` 核实仅打开了参考项目 `Mud Fishing (placeId: 74316050244110, universeId: 10772435474)`，未打开 Flip A Coin Place，严禁跨项目操作。以下 16 项运行验证保持 **Not Verified**：

1. 服务端与客户端启动（`assert(SystemMgr.Start())` + `ServerStorage.SystemMgrRegression:Invoke()`）
2. 新玩家进入与 `ProfileStore` 数据初始化（`ClientData.Initialized` / `RunClientPlayerAdded`）
3. 自动入座与动态座位重排
4. 首次 Flip 与连续 Flip（`CoinFlipSystem` + `EffectSystem` + 相机跟随）
5. 四项本局升级（`Value / Combo / Speed / Luck`）
6. Rebirth 与永久升级（`Coin Spread / Chain Start / Quick Start / Lucky Start`）
7. 多币玩法（`Multi Coin 2–5`、`Perfect Five`、`Edge Stand`）
8. 商店购买与背包装备（`Shop / Boosts / Inventory` + `DecorationSystem`）
9. Fake Player 补位与让座
10. 多人同步与 Table Bonus
11. UI 面板生命周期（`uiController` 打开/关闭/遮罩/手柄与触屏）
12. 玩家退出与清理（`PlayerRemoving` 顺序与 `ProfileStore` 会话释放）
13. 重登数据恢复
14. 服务器关闭（`BindToClose`）
15. Studio 测试能力与正式环境隔离（`TestSystem` / `StudioTestBridge` / `SystemMgrRegression`）
16. Analytics 与商业化模块初始化（`AnalyticsQueue` / `EcoSystem.ProcessReceipt` / `GetProductInfoAsync`）

### Exceptional Owner-Run Checks

- 双客户端 Table Bonus、重登持久化、Studio 资产复核（确认 7 个含 `Assets/init.meta.json` 未注册旧系统目录是否仍有 Studio 引用）与真机/真手柄手感复核。

## Actual Changed Files

汇总（不含工作区原有未跟踪文件 `docs/LAUNCH_FEASIBILITY_2026-12-14.md`）：修改 `62` 个、删除 `63` 个、新增 `62` 个文件。

- 治理与规则（21 个 CentralRules 受管文件 + 工程配置）：`.rules-sync.json`、`AGENTS.md`、`CLAUDE.md`、`.cursor/rules/00..50*.mdc`、`docs/FRAMEWORK.md`、`docs/UI_ARCHITECTURE.md`、`docs/tasks/TASK_TEMPLATE.md`、`docs/workflows/{INIT,NEW_TASK,CONTINUE,INSERT,VERIFY,DOCS,GOAL,DISCUSS}.md`、`tools/framework/framework_tool.py`、`aftman.toml`、`selene.toml`、`stylua.toml`、`.gitignore`（删除 `tools/rules/Sync-Rules.ps1`）。
- Flip A Coin 项目文档与归档：`README.md`、`docs/BOOTSTRAP.md`、`docs/PROJECT_LOGIC.md`、`docs/DECISIONS.md`、`docs/MCP_TESTING.md`、`docs/ANALYTICS_GUIDE.md`、`docs/TASK_STATE.md`、`docs/tasks/TASK-001.md`、`docs/ideas/README.md`、`docs/archive/README.md`、`docs/archive/TASK_STATE_LEGACY_2026-12-14.md`；清理 6 个过时 2026-07 软启动文档（`SOFT_LAUNCH_ANALYTICS.md`、`SOFT_LAUNCH_MANUAL_QA.md`、`SOFT_LAUNCH_RELEASE_GATE.md`、`LAUNCH_QA_EVIDENCE.md`、`LAUNCH_MEDIA_GUIDE.md`、`CREATOR_DASHBOARD_PACKAGE.md`）。
- 运行时核心与数据持久化：`src/ReplicatedStorage/Systems/{SystemMgr,ClientData,StudioTestBridge}.lua`、`src/ServerScriptService/{server,analytics}.server.lua`、`src/StarterPlayer/StarterPlayerScripts/{client,SystemMgrRegressionClient}.client.lua`、`src/ServerStorage/libs/ProfileStore.lua`（替换 `ProfileService.lua`）、`src/ServerStorage/modules/{DataManager,PlayerLeaderstats,AnalyticsQueue,GameAnalyticsBridge,BillboardManager}.lua`、`src/ServerStorage/modules/gameanalytics-sdk/`、`src/ServerStorage/classes/PlayerServerClass.lua`、`src/ServerStorage/tests/SystemMgrRegression.lua`、`src/ReplicatedStorage/configs/{GameConfig,Keys,DefaultData,Types}.lua`。
- 通用模块、模板与 UI 控制器：`src/ReplicatedStorage/modules/{Util,ModelModule,RateLimit,Localization,LocalizationStrings}.lua`、`src/ReplicatedStorage/Systems/Template/{init,ui,Presets}.lua`、`src/StarterGui/Main/uiController.lua`。
- 全部 18 个活跃系统标准化：`AnimateSystem`、`AnalyticsSystem`、`AnnouncementSystem`、`BuffSystem`、`CharacterSystem`、`CoinFlipSystem`（`init` + `ui`）、`DecorationSystem`、`EcoSystem`、`EffectSystem`、`FakePlayerSystem`、`GuiSystem`、`MusicSystem`、`PlayerSystem`（`init` + `ui`）、`PotionSystem`、`RebirthSystem`、`SettingSystem`（`init` + `ui`）、`TableSeatSystem`、`TestSystem`；并移除 7 个暂留未注册目录中失效的 `: Types.System` 标注（`BackpackSystem`、`DropSystem`、`PetSystem`、`QuestSystem`、`TrailSystem`、`WeaponSystem`、`WeatherSystem`）。
- 便携工具链：`tools/luneTests/{harness.luau,run.luau,README.md,specs/coinflip_presets.spec.luau}`、`tools/products/{create_product.py,update_prices.py,update_products.py,rename_unused_products.py,README.md}`、`tools/analytics/{query_metrics.py,OPEN_CLOUD_ANALYTICS.md}`、`tools/tests/test_portable_tools.py`。
- 遗留代码清理（删除 57 个源码/工具文件 + 6 个旧文档）：`SystemMgr Fail.lua`、`BaseSystem.lua`、`ProfileService.lua`、`WeaponAttributeEngine.lua`、`WeaponAttributes.lua`、`src/ReplicatedStorage/modules/GAModule/`（19 文件）、`tools/rules/Sync-Rules.ps1`，以及 11 个无运行依赖且无 `Assets/` 的纯脚本旧系统目录（`BoxSystem`、`DailySystem`、`DoorSystem`、`EventSystem`、`FreeRewardSystem`、`GiftSystem`、`NPCSystem`、`SeasonSystem`、`SiteSystem`、`SpinSystem`、`TradeSystem`）。

## Decisions / Deviations

- 见 `docs/DECISIONS.md`（2026-12-14 条目）：`GameConfig.IsPublished = false`；保留 `StarterGui.Main` Studio 资产边界并在原地升级 `uiController.lua`；保留含 `Assets/init.meta.json` 的 7 个未注册目录待 Studio 确认；未上线项目不新增冗余历史玩家迁移层；付费概率合规（`ArePaidRandomItemsRestricted`）作为独立后续事项记录，不随框架升级改商品效果。

## Handoff / Next

- 框架升级基线已收口并按项目所有者指令提交推送至 `main`。
- 后续独立任务建议：
  1. 在 Flip A Coin Studio 执行完整 Play 实测（含 `ServerStorage.SystemMgrRegression:Invoke()`、`TestSystem` 11 情景、双客户端 Table Bonus 与重登持久化）。
  2. 清理 Studio 遗留资源警告（含未启用 `WeaponSystem` 的归档音频 `1489924400` 及 7 个暂留未注册资产目录审计）。
  3. 正式上线前处理商业化合规复核（`ArePaidRandomItemsRestricted`）与评估 Studio Debug 存档隔离策略。

## Review / Acceptance

- AcceptedBy: Owner (explicit sign-off to commit & push baseline) + Independent AI read-only verification (Flip A Coin Studio `placeId: 132442104506631`, `universeId: 10039340550`)
- AcceptedCommit: Baseline commit on `main` (2026-12-14)
- AcceptanceDisposition: Accepted with Owner-Deferred follow-ups
- Owner-Deferred Items: 完整 Studio Play 16 项手工实测、真实购买测试、Lune 运行、遗留 `WeaponSystem`/7 个未注册资产目录清理、Studio Debug 存档隔离评估与付费概率合规复核。
- Evidence: 21/21 CentralRules `in-sync`；`framework-check` / `selene` 0 errors；19/19 portable tool tests OK；独立 AI 已复核 Flip A Coin Studio 核心模块一致性、7 Developer Products + 4 Game Passes 匹配、并完成 `EcoSystem` `ProfileStore` 单源原子发货确认、`LogPurchaseDelivery` 后置与 `GameConfig.UniverseId = 10039340550` 修正。
