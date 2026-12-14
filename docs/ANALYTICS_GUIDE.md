# Flip A Coin — 数据分析与埋点手册

本手册记录 Flip A Coin 在 SystemMgr 5.4 框架下的数据分析架构、保留的业务埋点事件字典与 Open Cloud 查询方法。外部服务密钥（GameAnalytics / Open Cloud API Key）不在仓库内硬编码；上线前按需补齐密钥配置即可启用。

## 1. 架构与环境隔离

- **通用发送队列层**：`src/ServerStorage/modules/AnalyticsQueue.lua`
  - **同步直发通道**（`LogOnboardingStepDirect` / `LogFunnelStepDirect` / `LogCustomEventDirect` / `LogResourceChangeDirect`）：用于低频关键节点（新手漏斗、离服会话汇总），避免短会话或 `PlayerRemoving` 期间丢失关键事件。
  - **动态限速队列通道**（`QueueResourceChange` / `QueueCustomEvent`）：按 `100 + 16 * CCU` 每分钟目标间隔严守 Roblox `120 + 20 * CCU` 限流预算。
  - **Studio 隔离**：所有向 Roblox `AnalyticsService` 的上报均在非 Studio 环境下发送；Studio 中保持静默、不污染线上指标。
- **业务埋点中枢**：`src/ReplicatedStorage/Systems/AnalyticsSystem/init.lua`
  - 维护真实玩家内存 Session 生命周期（Fake Player 严禁写入任何分析事件）。
  - 保留 `ScheduleModule` 定时 flush 与 `game:BindToClose` 关服刷出机制，并将自定义事件与经济流水统一接入 `AnalyticsQueue` 安全封装。
- **可选第三方 SDK 桥接**：`src/ServerStorage/modules/GameAnalyticsBridge.lua` + `src/ServerStorage/modules/gameanalytics-sdk/`；`src/ServerScriptService/analytics.server.lua` 默认注释待填，需由项目所有者自行配置 Flip A Coin 的 `gameKey` / `secretKey` 后启用。

## 2. 新手引导漏斗（Onboarding Funnel）

API：`AnalyticsService:LogOnboardingFunnelStepEvent`（经 `PlayerServerClass:LogOnboarding` 去重持久化至 `onboardingFunnelStep`）：

- 进服建档记录步骤 1 `login`。
- `CoinFlipSystem` 首局引导（v4）在首次入座、首次 Flip、首次升级、首次 Rebirth、首次购币与装备等节点依次上报，不与 `guideData.coinFlipOnboarding` 混写。

## 3. 经济流水（`LogEconomyEvent`，币种 `wins` / Cash）

- 由 `EcoSystem:AddResource` 统一上报 `Source` / `Sink`，通过 `AnalyticsQueue.ResolveEconomyTransactionType` 映射到 Roblox `Enum.AnalyticsEconomyTransactionType`：
  - `Gameplay`：`flip`、`tableJackpot`、`unknown`
  - `TimedReward`：`dailyGoal`
  - `Shop`：`runUpgrade`、`shop`、`buyPotion`
  - `IAP`：`robuxProduct`、`robuxDuplicateBundle`、`Store`

## 4. Flip A Coin 业务自定义事件字典

由 `AnalyticsSystem` 统一汇总并经 `AnalyticsQueue` 限流/直发：

| EventName | 触发源 | 说明 |
| --- | --- | --- |
| `coinflip_session_start` / `coinflip_session_end` / `coinflip_early_session_end` | `AnalyticsSystem` | 进服、离服时长分桶、翻币数与早期流失阶段 |
| `coinflip_device_profile` | 客户端 `ReportDeviceProfile` | 设备类型、视口分桶、输入方式 |
| `coinflip_seat_assigned` / `coinflip_first_seat_assigned_latency` | `TableSeatSystem` | 自动入座来源、座位与首座耗时 |
| `coinflip_flip_resolved` / `coinflip_first_flip_latency` / `coinflip_flip_count_milestone` / `coinflip_streak_milestone` | `CoinFlipSystem` | 翻币结果、连胜、pity/normal、首次翻币耗时及 10–500 里程碑 |
| `coinflip_run_upgrade` / `coinflip_first_run_upgrade` | `CoinFlipSystem` | 四项局内升级与首升 |
| `coinflip_rebirth` / `coinflip_rebirth_upgrade` | `RebirthSystem` | 重生次数、获得 RP 与永久升级 |
| `coinflip_shop_purchase` / `coinflip_item_equip` | `EcoSystem` | Coin / Desk / Chair 购买与换装 |
| `coinflip_purchase_funnel` / `coinflip_purchase_delivery` / `coinflip_gamepass_granted` | `EcoSystem` / `AnalyticsSystem` | 付费入口、弹窗结果、真实发货三阶段漏斗与 GamePass 授权 |
| `coinflip_potion_granted` / `coinflip_potion_used` / `coinflip_buff_active` | `PotionSystem` / `BuffSystem` | 付费药水入库、使用与 Buff 生效 |
| `coinflip_profile_xp` / `coinflip_daily_goal_completed` | `CoinFlipSystem` | Profile XP 成长与每日三目标完成 |
| `coinflip_table_jackpot` / `coinflip_edge_stand` | `CoinFlipSystem` | Perfect Five 全桌共享与 Edge Stand 触发 |
| `coinflip_input_action` / `coinflip_first_auto_toggle` / `coinflip_first_growth_panel_open` | `CoinFlipSystem` / `EcoSystem` / `RebirthSystem` | 输入方式、首次 Auto 切换、成长面板首次打开 |

## 5. Open Cloud 查询模板

配置本机 `tools/keys/roblox_analytics_key.txt`（需 Flip A Coin Universe 的 `universe.analytics:read` 权限，文件已被 `.gitignore` 忽略）后，使用 `--universe-id <YOUR_UNIVERSE_ID>` 显式指定目标运行：

```bash
# 离线预览请求计划（不联网）
python3 tools/analytics/query_metrics.py \
  --universe-id 10039340550 \
  --start 2026-12-07T00:00:00Z \
  --end 2026-12-14T00:00:00Z \
  --funnel FUNNEL_TYPE_ONBOARDING \
  --dry-run
```

详细参数见 [OPEN_CLOUD_ANALYTICS.md](../tools/analytics/OPEN_CLOUD_ANALYTICS.md)。
