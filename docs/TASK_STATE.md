# TASK_STATE

Flip A Coin 的任务索引。范围、证据和验收归任务契约。

> 2026-12-14 之前的旧任务队列（含当时未完成的「发布闭环与可复现 QA」）已完整归档至 [docs/archive/TASK_STATE_LEGACY_2026-12-14.md](archive/TASK_STATE_LEGACY_2026-12-14.md)，未完成项保持原始状态，不再占用新队列。

## Commit Pending

- [TASK-002 · The Luck Update 版本规划与三个 GOAL 草案](tasks/TASK-002.md) · 仅文档，待 Owner 提交，不阻塞 Goal1。

## The Luck Update · GOAL 入口

[版本规划](THE_LUCK_UPDATE.md) · 下列名称直接对应 GOAL 工作流的指定切片。当前是 Phase 0 提案，不参与普通「继续」选取。

| Owner 指令 | 契约 | 状态 |
|---|---|---|
| 实现 Goal1 | [GOAL-001 · UI 与交互重建](tasks/GOAL-001.md) | accepted · 锚定 `85dc4d0`（2026-12-15） |
| 实现 Goal2 | [GOAL-002 · 翻币与全桌反馈](tasks/GOAL-002.md) | accepted · 锚定 `b08cd5a`（2026-12-15） |
| 实现 Goal3 | [GOAL-003 · 收藏与成长](tasks/GOAL-003.md) | accepted · 锚定 `2f7d43b`（2026-12-16） |

## Ready

None.

## Paused

None.

## Active

None.

## Review

None.

## Accepted

- [TASK-004 · 移除运行时 UI 缩放与尺寸覆写，全面迁回纯 Scale 布局](tasks/TASK-004.md) · Antigravity · 已移除 `applyResponsiveScales`、全部 `ResponsiveScale`（`UIScale`）与运行时像素布局覆写，Studio 活动 UI 全量迁回纯 Scale（0 `UITextSizeConstraint`、纯 Scale `UICorner` 与 `ScaledSize` 描边），清理已删除的 `StarterGui.Main` 活跃引用，解除 `GoalBar` 通知互斥隐藏并实现纯 Scale 顶部动态居中与顶栏安全区避让；四档模拟、单客户端 Play 冒烟、静态检查、独立 AI 审查及 Owner 复核全部通过（2026-12-17，提交锚点 `9de9dd6`）。
- [TASK-003 · UI 排版字号修复、LoadingScreen 重构、金币同步去闪烁与开发指令替换 QA](tasks/TASK-003.md) · Antigravity · 已完成顶部提示与引导避让、清除全部 135 个 `UITextSizeConstraint` 回归 Rule 26、修复引导 Ripple 正圆居中、暖金酒馆 `LoadingScreen` 重构与无阻塞自动入座衔接、单一 `flipCashMask` 与 `deferClientSync` 根治翻币闪绿/剧透、移除 `TestSystem`/`StudioQA` 并上线服务端 `TextChatCommand` 开发指令、重设计 `Rebirth` 左栏；四档设备模拟器核验、单客户端 Play 冒烟、独立高风险 AI 审查与 Owner 复核收尾全部通过（2026-12-17，提交锚点 `a628816`）。
- [GOAL-003 · 收藏与成长](tasks/GOAL-003.md) · Gemini Neon · 已完成双面成就硬币 `coin_ember` / `coin_twin_crest` 与 9 枚自绘图标上传接入 `Textures.lua`、4 项持久字段与幂等成就/追溯/称号/纪录引擎、Collection 收集度与 GoalBar 追踪/每日切换、可选 `Windows.Profile`、0 污染 Auto 摘要（含在途与速停速启双时序隔离）与跨日 0 进度展示、Owner 真实 DataStore 往返验证、Phase 3 试玩确认与 Phase 4 全切片独立审查收敛（2026-12-16，提交锚点 `2f7d43b`；子契约 [01](tasks/GOAL-003-01.md)–[03](tasks/GOAL-003-03.md) 同步 `accepted`）。

- [GOAL-002 · 翻币与全桌反馈](tasks/GOAL-002.md) · Gemini Neon · 已完成 1–5 枚无重叠交错扇形落点、Lucky Coin 重掷弹跳与 Edge Stand 平衡表现、低眩光分档 3D VFX 与 18 项分层/上升音阶音效、Perfect Five / Table Bonus 准确归属与连发 `(x N)` 叠字重放、连胜 HUD 升温与下一节点提示、3 项审计资源 ID 核验、Phase 3 试玩验收与 Phase 4 独立审查收敛（2026-12-15，提交锚点 `b08cd5a`；子契约 [01](tasks/GOAL-002-01.md)–[03](tasks/GOAL-002-03.md) 同步 `accepted`）。
- [GOAL-001 · UI 与交互重建](tasks/GOAL-001.md) · Gemini Neon · 已完成暖金酒馆 UI v3 重建、3D 灯光调优、30 枚自绘资产上传接入、服务端 `expectedLevel` 防重入保护、多轮独立高风险审查收敛与 Owner 试玩验收（2026-12-15，提交锚点 `85dc4d0`，物理触控/物理手柄硬件实操记为 `Owner-Deferred`；子契约 [01](tasks/GOAL-001-01.md)–[05](tasks/GOAL-001-05.md) 同步 `accepted`）。
- [TASK-001 全量框架升级与项目现代化迁移](tasks/TASK-001.md) · Antigravity · 已完成 SystemMgr 5.4、ProfileStore、显式 RemoteMethods、原子发货确认、UniverseId 对齐、治理文档、便携工具链与遗留清理（2026-12-14，含 Owner-Deferred 后续 Studio 实测与资产清理项）。

## Blocked

None.
