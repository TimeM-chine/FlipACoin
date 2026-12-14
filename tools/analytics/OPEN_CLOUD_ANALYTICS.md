# Open Cloud Analytics 接入笔记

本页记录 2026-09-29 与 2026-10-01 对 Roblox Open Cloud 分析接口的接入观察。当前 API 以文末官方文档为准。

## 身份与密钥

- 使用目标项目明确确认的 UniverseId；不从继承的 GameConfig 取默认目标。查询脚本要求显式 `--universe-id`、`--start` 和 `--end`，没有默认旧 Universe 或固定日期。
- API key使用环境变量 `ROBLOX_ANALYTICS_KEY`，或 `tools/keys/roblox_analytics_key.txt`；该目录由 Git 忽略。实际查询需确认 key 拥有目标 Universe 的分析权限。
- 认证头：`x-api-key: <key>`。分析查询需要 scope `universe.analytics:read`。
- 产品创建用 key 在 `tools/keys/roblox_api_key.txt`（`tools/products/create_product.py`），与分析 key 分开。

## 可用端点

| 用途 | 方法与路径 | 说明 |
| --- | --- | --- |
| Universe 元数据 | `GET https://apis.roblox.com/cloud/v2/universes/{U}` | 无需分析 scope，key 即可 |
| Place 元数据 | `GET https://apis.roblox.com/cloud/v2/universes/{U}/places/{P}` | Place 路径挂在 universe 下 |
| 指标时序 | `POST https://apis.roblox.com/analytics-query-api/v1/universes/{U}/metrics` | 异步，见下文 |
| 维度取值 | `POST https://apis.roblox.com/analytics-query-api/v1/universes/{U}/dimension-values` | 同样异步；查询 funnel 名/步骤名用它 |
| 异步结果 | `GET .../operations/metrics/{id}`、`GET .../operations/dimension-values/{id}` | 轮询至 `done=true` |
| 公开游戏数据 | `GET https://games.roblox.com/v1/games?universeIds={U}` | 无需 key |

官方说明中**没有 REST 接口**、只能看 Creator Dashboard 的内容：DAU/MAU 明细、收益拆解与打款历史、审核与举报管理、体验评分管理。

## 请求体形状（实测踩坑）

指标查询 body 必须是**扁平** `QueryRequest`，不要包一层 `request`：

```json
{
  "metric": "AverageSessionLengthMinutes",
  "granularity": "OneDay",
  "startTime": "2026-09-21T00:00:00Z",
  "endTime": "2026-09-30T00:00:00Z",
  "breakdown": ["Platform"],
  "filter": [
    {"dimension": "FunnelName", "values": ["FUNNEL_TYPE_ONBOARDING"], "operation": "IN"}
  ]
}
```

- `granularity` 用枚举：`OneMinute` / `HalfHour` / `OneHour` / `OneDay` / `OneWeek` / `OneMonth` / `None`。传 `DAILY` 会 400。
- `filter[].operation` 必填。实测合法值至少包括 `IN`、`MATCH`；`EQUALS` / `CONTAINS` 会 400。
- `dimension-values` 的 body 同样需要 `metric` 字段，不能只传 `dimensions`。
- 提交成功返回 `202` + `path`（`.../operations/metrics/<id>`），轮询 GET 取 `response.values[].dataPoints`。偶尔会直接 `200` 且 `done=true`。
- **轮询 URL 必须带 universe 前缀**：`GET https://apis.roblox.com/analytics-query-api/v1/universes/{U}/operations/metrics/{id}`（dimension-values 同理）。不带 universe 的 `/v1/operations/metrics/{id}` 会 404。
- 返回形状：`values[].breakdowns = [{dimension, value}]` + `values[].dataPoints = [{time, value}]`（不是 `startTime`/扁平 dimension）。
- 指标名区分大小写。不存在的指标返回 400（`The metric with name X was not found`），不是 404。
- 漏斗类指标 `granularity` 实测只接受 `OneDay` / `None`；`HalfHour` / `OneHour` 会 400。`FunnelUserTotalCount` 等计数指标只有 `None`，要逐日就按天发请求。
- 数据有滞后：funnel 可到当天，engagement/visits/DAU/收入常缺最近 1–2 天。
- `universes/{U}/places/{P}/versions` 对当前 key 返回空 errors，**拿不到历史发布时刻**；place `updateTime` 只反映最近一次发布。
- **Error Reports 没有 REST API**（`/error-reports`、`/crash-dumps` 等均 404）。脚本报错只能看 Creator Dashboard。
- 服务器日志在 Observability：`GET /server-management/v1/universes/{U}/places/{P}/versions/{V}/game-servers/{jobId}/logs`，需要 scope `universe:read`；当前 analytics key 会 403。
- 商品/通行证用旧端点：`GET /developer-products/v2/universes/{U}/developer-products/creator`、`GET /game-passes/v1/universes/{U}/game-passes/creator`。

## 指标与维度备忘

- 参与度常用：`AverageSessionLengthMinutes`、`AveragePlayTimeMinutesPerDAU`、`Visits`、`ForwardD1Retention`、`ForwardD7Retention`、`DailyActiveUsers`、`MonthlyActiveUsers`、`DauMauStickiness`、`TotalPlayTimeHours`。
- `DAU` / `MAU` / `VisitCount` / `PlayingUsers` **不是**合法 metric 名；用 `DailyActiveUsers` / `MonthlyActiveUsers` / `Visits`。
- 变现：`AverageRevenuePerUser`（ARPDAU）、`AverageRevenuePerPayingUser`（ARPPU）、`DailyRevenue`、`PayingUsers`、`PayingUsersCVR`。
- 漏斗：`FunnelCohortCompletionRate`、`FunnelCohortSessionCompletionRate`（granularity 支持 `OneDay`/`None`）。
- **漏斗人数**：`FunnelUserTotalCount`（用户数）、`FunnelStepTotalCount`（会话数），granularity **只有 `None`**。当时观察到单步「发生型」漏斗的 completion rate 恒为 1.0；实际解释须结合目标项目的埋点。
- 漏斗 churn：`FunnelUserChurnRate`、`FunnelStepChurnRate`（granularity 只有 `None`）。
- `FunnelName` 对 funnel 指标是 **filter-only**，不能当 `breakdown`；要按 funnel 对比就对每个 `FunnelName` 发一次查询。
- `FunnelStep` 可以 `breakdown`，返回的是 `value:"1"` 这类序号，显示名要用 `dimension-values` 查（具体步骤名由目标项目埋点决定）。用序号当 filter 值不一定生效，稳妥做法是不加 step filter、拿全量再本地筛。
- 投放拆分维度：`AcquisitionSource`（`SponsoredAds` / `SearchAds` / `Search` / `Friends` / `ContinueToPlay` / `Others` / `HomeRecommendation`）。可以配 `UniqueUsersWithImpressions` / `UniqueUsersWithClicks` / `UniqueUsersWithPlaySessions` / `ImpressionCVR` / `ClickCVR` / `EndToEndCVR`。

## 本地查询工具

`query_metrics.py` 保留异步提交、轮询、维度发现、数据点展平和摘要输出。
日期使用带时区的 ISO 8601 时间；自定义漏斗通过重复的 `--funnel` 参数指定，未指定时只构造通用参与度指标查询。
可以用重复的 `--metric` 指定指标，覆盖默认参与度集合。

```powershell
python tools/analytics/query_metrics.py --help
python tools/analytics/query_metrics.py --universe-id <目标UniverseId> --start <起始ISO时间> --end <结束ISO时间> --dry-run
```

`--dry-run` 只输出请求计划，不读取凭据、不访问网络、不写原始结果。移除该参数才执行只读远程查询；可用 `--output` 指定 JSON 输出路径。
更换项目通常需要设置 UniverseId、查询日期、该 Universe 的分析密钥权限，以及实际存在的漏斗/步骤；通用查询与响应处理代码无需重写。

## 文档入口

- Analytics 特征参考：`https://create.roblox.com/docs/cloud/reference/features/analytics.md`
- 指标/维度全表：`https://create.roblox.com/docs/en-us/cloud/guides/analytics/metrics.md`
- Cloud 文档索引：`https://create.roblox.com/docs/cloud/llms.txt`

Studio MCP 的 `http_get` 只接受以 `.md` 或 `llms.txt` 结尾的 docs URL。
