# DECISIONS

## 2026-12-14 全量框架升级至 SystemMgr 5.4

- **发布状态（FRAMEWORK 规则 40）**：`GameConfig.IsPublished = false`（项目尚未正式上线）。未上线阶段不引入历史生产玩家迁移兼容层，但完整保留 Flip A Coin 现有业务持久字段，且不执行任何线上 DataStore 清除操作。
- **持久化引擎**：由旧版 `ProfileService` 升级为 `ProfileStore`（store 名称 `"FlipACoinPlayerData_v1"`，key 前缀 `"Player_"`），由 `SystemMgr` 统一编排离服清理顺序：`ListenMoving` -> 清理系统 `players`/`tasks` -> `PlayerServerClass.PlayerRemoving` -> `DataManager.PlayerRemoving` (`profile:EndSession()`)。
- **Remote 契约**：所有已注册活跃系统统一迁移至 `localOnlyMethods` + 显式 `RemoteMethods = { ClientToServer = {...}, ServerToClient = {...} }`，`compatibilityRemoteSystems` 保持为空；Client→Server 入口使用 `Util.ResolveRequestingPlayer(sender, player)` 校验真实发送者。
- **UI 所有权与 Studio 边界**：保留现有 Studio-owned `StarterGui.Main`（含 `Frames.{Shop, Boosts, Inventory, Rebirth, StudioQA, Mask}`、`Elements`、`Buttons`）、`Notifications`、`ToolTips` 和 Rojo 映射，不通过代码重建可编辑 UI。`StarterGui/Main/uiController.lua` 原地升级以同时满足新版 Controller 契约（`BindButton`、View Registry、Window State 回调、Audio/Backpack Adapter）与 Flip A Coin 既有手机/平板/手柄/单频道通知/新手引导能力。将来若需把视觉根拆分为 `UIRoot / UIFullscreen / UIRuntime`，作为独立 Studio 配合任务执行。
- **遗留资产保护**：确认无运行依赖且无 Studio `Assets/` 的纯脚本旧系统（11 个目录）、`SystemMgr Fail.lua`、`BaseSystem.lua`、`WeaponAttributeEngine.lua`、`WeaponAttributes.lua`、`GAModule`、`ProfileService.lua`、`Sync-Rules.ps1` 已安全清理；含 `Assets/init.meta.json` 的 7 个未注册旧目录（`BackpackSystem`、`DropSystem`、`PetSystem`、`QuestSystem`、`TrailSystem`、`WeaponSystem`、`WeatherSystem`）在未连接 Flip A Coin Studio 复核前先保留不删，防止 Rojo 误删潜在 Studio 资产。
- **付费概率合规后续事项**：现有 Lucky Charm / Apex 礼包等商品 ID 与权益在本次框架迁移中保持原样；付费概率与 `PolicyService:GetPolicyInfoForPlayerAsync` (`ArePaidRandomItemsRestricted`) 复核按既有结论保留为独立后续业务决策（详见 `docs/LAUNCH_FEASIBILITY_2026-12-14.md`）。
- **外部服务配置缺口**：`ServerScriptService/analytics.server.lua` 默认保持注释待填状态，未写入任何参考项目或硬编码密钥；主线分析统一走 `AnalyticsSystem` + `ServerStorage/modules/AnalyticsQueue.lua` -> Roblox `AnalyticsService`。
- **Place / Universe ID 与 Studio 调试存档**：`GameConfig.PlaceId = 132442104506631`、`GameConfig.UniverseId = 10039340550` 已与 Flip A Coin Studio 实测值对齐。`DataManager` 的 `GameConfig.IsDebug` 沿用参考项目设计（仅 Studio 生效，线上恒为 `false`）；正式上线前可按需评估将 Studio 调试存档隔离到独立 dev Store 或关闭 `IsDebug`。
- **留待后续任务的遗留项**：Studio 日志中 `WeaponSystem` 归档音频 `1489924400` 及 7 个未注册资产目录的清理、未知资源类型警告排查，以及 `ArePaidRandomItemsRestricted` 合规评估，均列为后续独立任务处理。
