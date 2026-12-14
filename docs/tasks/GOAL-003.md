# GOAL-003 · 收藏与成长

- Status: idea
- Priority: P1
- Source: user
- Owner / Session: Owner 决定经济与试玩，Gemini Neon 实现，2026-12-14 规划草案
- Branch: main
- Base Commit: c46c11178f03454d21e4e6bcbf3b12057a4c90eb
- Depends On: [Goal1](GOAL-001.md) 的 Collection 与目标栏、[Goal2](GOAL-002.md) 的结果口径，实施时重锚两者完成后的提交。
- Conflicts With: 其他装备、奖励、数据层或翻币结算任务
- AcceptanceMode: hybrid
- Risk: high（物品拥有权、持久化、成就与经济）
- Verifier: independent_ai
- ReviewFocus: 多条解锁路径同时满足、重进与迟到消息下是否重复授予；存档兼容、付费权益与真实玩家统计是否相互隔离。
- RequiredEnvironment: macOS BOOTSTRAP、Studio MCP Edit / Play，1 客户端，Rojo 短脚本探针确认出现和撤回。仅 Owner Studio 测试账号，持久化须真实 DataStore、Stop、Play。
- RequiredContext: [总规划](../THE_LUCK_UPDATE.md)「阶段交接与风险」「统一视觉与资产」；[PROJECT_LOGIC](../PROJECT_LOGIC.md) §7.4a、§7.4b、§8.4、§9.4–9.5；[FRAMEWORK](../FRAMEWORK.md) §8 规则 42、4–6、16–19、24–31、32–36、39–40；[MCP_TESTING](../MCP_TESTING.md)「StudioTestBridge」「清理清单」；[GameConfig](../../src/ReplicatedStorage/configs/GameConfig.lua) 的 IsPublished、DailyGoals 和 ComboNamesByHeadsCount。
- ValidationBudget: 子任务静态、格式、确定性数据矩阵各一轮，集成回归和真实重进按下方场景；收尾全差异复查。
- OwnerInteractionBudget: 15 分钟
- RuntimeRounds: 1（Owner 试玩）

## Goal

玩家能在 Collection 中选定一枚未获得的硬币，看到真实条件和进度，达成后装备并在重进时保持。每日目标、个人纪录和自动翻币收益各有清晰口径。

## Scope

### 成长路径

1. 在 Goal1 的 Coins 页增设收集数、稀有度、来源和追踪。普通购买、条件解锁、限定与已拥有明确区分。追踪只替换已有目标栏，取消后恢复原成长目标。
2. 首批提案为两枚双面硬币。Ember 通过首次达到已有三连胜目标获得，Twin Crest 通过首次解锁第二枚硬币获得。先检查稳定 ID、已有同类模型和权益冲突，再由 Owner 批准数量、条件、是否追溯、属性与模型归属。建议沿用基础属性，用外观体现成就。
3. 图鉴展示已收集的模型和未获得的线索。首个称号建议由同一成就派生，允许隐藏。收藏里程碑优先给图章或称号。隐藏收藏只用于可验证的玩法事件，避免不可达的进度。
4. 个人页展示最佳连胜、总翻掷、累计正面与累计翻币收益。单次最高收益、Perfect Five 次数、幸运事件次数若无历史证据，选择明确的统计起始点或仅展示本次会话。不得根据余额倒推。
5. 复用当前 DailyGoals 和服务器已领奖状态。每日进度与下一个目标可切换，已自动到账不再提供二次领取。Auto 摘要按本次连续自动阶段已确认的翻币结果累计次数、持续时间和翻币收益，排除消费、充值、每日奖励及旁观分红。若来源无法可靠区分，Phase 0 说明最小改动。
6. 个人页、成就与同桌显示保持可选，沿用已有头顶信息层级，不新增强制弹窗或常驻菜单。

### 数据与经济决策

| 事实或边界 | 建议与需确认事项 |
|---|---|
| [DefaultData](../../src/ReplicatedStorage/configs/DefaultData.lua) 已有 ownedCoins、equippedCoin、bestStreak、lifetimeFlips、lifetimeHeads、lifetimeCashEarned、dailyClaim、rebirthTree | 先核对字段维护点和 Goal2 后的语义。由现有数据计算收集数和可追溯成就。拥有权与当前装备分开，不因重复事件重新发奖或替换装备 |
| [EcoSystem](../../src/ReplicatedStorage/Systems/EcoSystem/Presets.lua) 的硬币、桌搭、椅子均参与加成 | 保留既有权益。建议新增 Coin 强调玩法与收藏，Desk 强调桌面演出，Chair 强调身份外观。对现有数值重分配先列旧新差异、付费影响与补偿选项 |
| Coin Spread 改币数，其他永久升级提供开局基线 | 以当前树作对照，评估永久能力是否真正改变决策。比较新号、双币、五币下首次升级、下一次重生和装备回本；区分手动 / Auto 与免费 / 已有权益。只提交有依据的改动 |
| 规划基线 IsPublished = false | 实施前重读值及规则 40，记录 schema 与旧档决定。新增持久字段逐一说明类型、默认值、写入时点、同步消费者、兼容、回退与测试，不提前增加空字段 |

Phase 0 提交经济对照表，列明假设、计算来源、奖励触发、期望变化、上限和风险。新物品、解锁、追溯、称号、持久纪录、价格和公式分别确认。未获批准的调整保持原状，不能把示例值视作最终配置。

### 初步分解与写入边界

路径相对 `src/ReplicatedStorage/`，S 代表 Systems。每个子任务在启动时按实际文件复核并建对应子契约。

| 顺序 | 唯一写入范围 | 风险 | 推进信号 |
|---|---|---|---|
| A 藏品资产 | Studio 的新增币模型、缩略图及称号图标，暂不进入正式掉落 | medium | 正反面、缩略图、比例与 Goal2 多币扇形展示一致，来源和替换记录完整 |
| B 权威数据与配置 | configs 的 Keys、DefaultData、DebugData、GameConfig 及 S 中 CoinFlipSystem、EcoSystem 必需的 init.lua 和 Presets.lua，必要的 RebirthSystem/Presets.lua 和同批新增逻辑测试 | high | 批准的配置、读写与真实消费者一起落地。越权、重复、旧档、重进路径通过且独立审查闭合 |
| C 展示与追踪 | S 中 EcoSystem/ui.lua、CoinFlipSystem/ui.lua、必要的 PlayerSystem/ui.lua 与对应 Studio 视图。若 B 新增字段必须同批交付客户端消费者，则相关文件整体归 B，C 仅做剩余视图 | medium | 完整追踪、获得、装备、每日、称号和 Auto 回归，四端布局通过 |

回退时先停用新增入口和授予来源，保留可读取已获物品的定义与字段。不得通过删玩家数据或覆盖既有商品 ID 回退。记录恢复 Studio 资产引用与兼容脚本的方法。

## Out Of Scope

真实付费商品调整、自动发布、生产数据操作、未经批准的经济重做、大型任务树、交易、额外结算货币及重新实现前两期界面。

## Acceptance Criteria

- [ ] AC-1 收集分子分母、来源、稀有度与可达条件一致。切页、追踪、取消、解锁和装备后状态正确。已批准的新币在模型、图标、桌面和双面结果中一致。
- [ ] AC-2 老账号已满足条件、新号恰好达标、重复达标、同时达标、离开重进和未拥有直接装备均有明确结果。无重复授予、越权、付费权益损失或伪造历史纪录。
- [ ] AC-3 个人纪录区分轮数与正面数。每日目标跨日刷新、单次到账。Auto 开停、手动混用、换装、消费和重生不污染本次统计。称号可隐藏。
- [ ] AC-4 真实存储重进验证各字段，旧档可读，正式配置与批准的经济对照表一致。任何未调整项有基线对照。
- [ ] AC-5 首翻到双币、换装、全桌结果、图鉴、回流串玩无前两阶段回归。提交实装资源索引、交接文档、Owner 反馈及独立审查闭环。

## Validation

### Required Cheap Checks

- [ ] 运行 BOOTSTRAP 的格式、lint、framework-check、git diff --check，资产树改变做 Rojo 构建。对照数据键、配置引用与商品 ID，执行解锁、跨日、重放、Auto 收益和经济样本矩阵。
- Result / Evidence: Not Verified，草案。

### Conditional Runtime Checks

- [ ] 对 Owner 账号做原始快照和真实存储读写核对，排除 DebugData 覆写。验证既有档、达标前后、重复授予、切装、Stop → Play，再检查并恢复测试数据。API 不可用则记录阻塞，不以 mock 代替。
- [ ] 验证改动页面四档设备、真实输入与滚动；核对新币 1–5 枚落点、每日进度、重生前后与 Goal2 结果。实测证据注明提交、环境、客户端数、同步方法和步骤。

### Exceptional Owner-Run Checks

- Phase 3 由 Owner 单客户端试玩，15 分钟或遇阻即停。主观收藏价值和下一步决策需本人判断。选定目标 → 验证一次达成与装备 → 查看纪录与 Auto 摘要 → 重进。填[反馈表](../workflows/GOAL.md#phase-3--owner-play-session)，评价目标清晰度、收集动力、升级与重生节奏、收益理解和长期吸引力。

## Actual Changed Files

- 无实施改动，规划草案归 TASK-002。

## Decisions / Deviations

- 新奖励与新永久能力保留为待选设计。以可证明的玩法事实决定收藏资格，且不引入独立的第二套货币或奖品账本。

## Handoff / Next

- Goal2 验收后由 Owner 指定「实现 Goal3」，准备数据和经济决策表并完成 Phase 0。最后按[版本交接](../THE_LUCK_UPDATE.md#阶段交接与风险)汇总三个 GOAL 的证据。

## Review / Acceptance

- AcceptedBy: 待审
- AcceptedCommit: 未提交
- AcceptanceDisposition: 全部 AC 为 Not Verified
- Owner-Deferred Items: None
- Evidence: 尚无实施证据
