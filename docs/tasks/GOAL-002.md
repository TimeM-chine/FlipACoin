# GOAL-002 · 翻币与全桌反馈

- Status: idea
- Priority: P1
- Source: user
- Owner / Session: Owner 试玩，Gemini Neon 实现，2026-12-14 规划草案
- Branch: main
- Base Commit: c46c11178f03454d21e4e6bcbf3b12057a4c90eb
- Depends On: [Goal1](GOAL-001.md) 的验收、提交、通知和输入交接。届时更新实施基线。
- Conflicts With: Goal1 / Goal3 同时修改翻币 UI、结果和场景资产
- AcceptanceMode: hybrid
- Risk: medium（现有结果的客户端演出）。如批准奖励或服务端经济变动，单列 high 子契约并同步最高风险。
- Verifier: independent_ai
- ReviewFocus: 表现链中断或重放不得改变结算、阻塞下一轮；观察者、假人和离座后资源隔离。
- RequiredEnvironment: macOS BOOTSTRAP，Flip A Coin Studio MCP，Rojo 注释探针出现和撤回复核，Studio 资产另查，默认 1 客户端。
- RequiredContext: [总规划](../THE_LUCK_UPDATE.md)「统一视觉与资产」「阶段交接与风险」；[PROJECT_LOGIC](../PROJECT_LOGIC.md) §7.3b、§7.4c、§8.4；[FRAMEWORK](../FRAMEWORK.md) §8 规则 42、5–6、16–21、25–28、32–36；[MCP_TESTING](../MCP_TESTING.md)「框架回归与 Flip A Coin Studio QA 情景」「清理清单」。
- ValidationBudget: 每个子任务一轮静态、格式、结果矩阵及下方演出验收，收尾全差异复查。
- OwnerInteractionBudget: 15 分钟
- RuntimeRounds: 1（Owner 试玩）

## Goal

玩家能从落币动作、声音和收益文字辨认普通结果、连胜、幸运重掷、立币与全桌奖励，连续自动翻币时仍看得清币面、下一步操作和桌友动态。

## Scope

### 一轮翻币的表现

| 时点 | 本人 | 同桌观察者 |
|---|---|---|
| 起手与飞行 | 立即反馈已受理，手动可短暂跟随，Auto 保持稳定视角。按实际币数规划扇形落点 | 在对应座位播放，绝不接管本机镜头 |
| 反面 / 正面 | 反面轻响，保底额可读；正面金色短闪和清脆音。总收益只出现一次 | 简短落地提示，避免遮挡本人 |
| Lucky Coin / Edge Stand | 有真实重掷证据时显示弹起和最终面；立币有短暂平衡、停留与额外奖励说明。不可凭最终结果编造中间过程 | 低干扰的特殊姿态或光环 |
| 连胜与组合 | 按既有阈值逐级强化火焰和音阶，展示下一可达节点；中断时收束。正面数与连胜轮数分别表达 | 在真实座位上突出高连胜，玩家更换和离座时清理 |
| 首次双币 / Perfect Five | 解锁预览和首次实际双币区分。最高级演出合并组合、收益与共享提示，忙时压缩低优先级消息 | 标明触发者与实际获益，不为未获奖者显示到账 |

现有 [GameConfig](../../src/ReplicatedStorage/configs/GameConfig.lua) 已定义 Pair、Triple、Four Heads、Perfect Five 和 TableJackpot。[Presets](../../src/ReplicatedStorage/Systems/CoinFlipSystem/Presets.lua) 负责组合命名与 Lucky Coin 重掷。复核真实 payload、现有里程碑和 [EffectSystem](../../src/ReplicatedStorage/Systems/EffectSystem/init.lua) 的每座持久币、特效、镜头释放与回调时机。保留一处组合判定，不单独再算 Quad 或 Lucky Bounce 奖励。

### Phase 0 选择

推荐先把现有 Table Bonus 做成可见的共同庆祝。Golden Coin 若采用，需明确何时由服务端决定、何时展示、退出与重连如何处理。Table Fever 若采用，需定义贡献者、参与资格、跨座位切换、计时与共享上限。默认不引入这两种新经济机制。增加任何收益前交独立的触发、概率、期望收益、叠加及防重复方案，由 Owner 取舍并更新 AC 和风险。

### 初步分解与写入边界

路径相对 `src/ReplicatedStorage/Systems/`。开工核对 Goal1 交接再冻结，按批准范围为 medium / high 项建子契约。

| 顺序 | 独占文件或 Studio 实例 | 风险 | 推进信号 |
|---|---|---|---|
| A 动作与资源 | EffectSystem/init.lua、Presets.lua、该系统 Studio 硬币表现、粒子与阴影资源 | medium | 1–5 枚的正反面、落点和镜头正确，慢放和连续翻掷无遗留 |
| B 声音和同桌层次 | MusicSystem/Presets.lua、AnnouncementSystem/Presets.lua、AnnouncementSystem/ui.lua，关联 Studio 音源 | medium | 声音可辨，静音和低粒子设置生效，分清本人和桌友 |
| C 结果与成长 | CoinFlipSystem/ui.lua、RebirthSystem/ui.lua 及 Goal1 交接的结果与里程碑视图 | medium | 重掷、立币、连胜、组合与全桌通知不重复，Auto 与手动串玩通过 |

切换前记录旧资源路径、音量、镜头参数和座位绑定。失败时按 C → B → A 恢复已变更资产及对应脚本，检查旧落地回调。上传策略沿用总规划，任何缺失资源单列。

## Out Of Scope

重写结算、提高奖励或概率、修改冷却、增设付费机会、图鉴及成就存档、重建酒馆地图。未批准的候选事件不得出现虚假预告。

## Acceptance Criteria

- [ ] AC-1 手动与自动的 1–5 枚结果均与服务端一致。各币不互相压盖，特效退去可辨币面；快速下一轮、换装、重生和离座均恢复相机并清理临时对象。
- [ ] AC-2 连胜递增、中断、刷新纪录、重掷、立币及各组合有可区分的反馈，静音仍可读。不改翻币时间、实际收益或每日进度，不额外请求结算。
- [ ] AC-3 Perfect Five 显示正确触发者和获奖范围，同一结果不得重复庆祝或发奖。假人不能触发真实玩家奖池；旁观动作不覆盖本人结果。
- [ ] AC-4 逐项定位[审计](../THE_LUCK_UPDATE.md#体验审计)中的资源错误，替换确认影响主线的资源并验证加载。提交关键画面、声音清单、原始依赖、测试边界及恢复路径。

## Validation

### Required Cheap Checks

- [ ] BOOTSTRAP 格式、Selene、framework-check、git diff --check，资产或树变化做 Rojo 构建。矩阵覆盖正面数 0–币数、完美条件、连胜断点、本人 / 桌友 / 假人、重复与迟到结果。对照改动前后服务端奖励。
- Result / Evidence: Not Verified，草案。

### Conditional Runtime Checks

- [ ] 通过现有 QA 的 freshRun、multiCoin2–5、edgeStand、perfectFive、notificationPriority、longSession 和自然结果取证。核对单轮对应一次结算，连续 Auto 后停机，比较残留特效、镜头、连接与座位资源。强制演出不能证明自然触发率。
- [ ] 按 UI 工作流检查改动视图在四档设备的安全区、遮挡和缩放。复测音量和粒子设置。真实跨端隔离若无法单端证明，按 AGENTS 的六项要求另报最小双客户端场景。恢复测试状态。

### Exceptional Owner-Run Checks

- Phase 3 由 Owner 1 人 1 客户端试玩，15 分钟或遇阻即停。主观节奏、镜头舒适和瞬时效果需本人判断。手动单币 → 多币 → 特殊结果 → 连续 Auto → 同桌观察，填[反馈表](../workflows/GOAL.md#phase-3--owner-play-session)。维度为翻币节奏、连胜感、多币兴奋度、声音疲劳、画面遮挡与共享奖励可理解性。

## Actual Changed Files

- 无实施改动，规划草案归 TASK-002。

## Decisions / Deviations

- 结果决定表现。预兆不可泄露隐藏保底逻辑；若现有信息不足，先明确可表达的事实。资产改造以实际可见问题为依据。

## Handoff / Next

- Goal1 完成后由 Owner 指定「实现 Goal2」，校准交接路径，呈现 Phase 0。移交 [Goal3](GOAL-003.md) 已核实的结果、统计口径及特殊事件证据。

## Review / Acceptance

- AcceptedBy: 待审
- AcceptedCommit: 未提交
- AcceptanceDisposition: 全部 AC 为 Not Verified
- Owner-Deferred Items: None
- Evidence: 尚无实施证据
