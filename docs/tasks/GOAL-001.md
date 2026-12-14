# GOAL-001 · UI 与交互重建

- Status: idea
- Priority: P0
- Source: user
- Owner / Session: Owner 审批与试玩，Gemini Neon 主实现，2026-12-14 Phase 0 提案
- Branch: main
- Base Commit: c46c11178f03454d21e4e6bcbf3b12057a4c90eb
- Depends On: [TASK-002](TASK-002.md) 规划交接。实施前核对 HEAD，记录现有未提交文档归属。
- Conflicts With: 同时写入 StarterGui、UIRuntime、相关系统 UI 和 Studio 视图的工作。规划时无 Active。
- AcceptanceMode: hybrid
- Risk: high（普通商品购买入口、装备与重生请求整合，服务端规则保持不变）
- Verifier: independent_ai
- ReviewFocus: 根节点切换后是否仍有旧路径等待、重复输入或遮罩抢焦点；合并窗口后商品身份、余额与引导是否仍由真实服务端结果驱动。
- RequiredEnvironment: macOS，BOOTSTRAP 工具链，Flip A Coin Studio MCP Edit / Play，1 客户端，Rojo 双向注释探针确认同步，Studio 树另行核对；详见 Validation。
- RequiredContext: [总规划](../THE_LUCK_UPDATE.md)「统一视觉与资产」「体验审计」；[README](../../README.md)「产品 Non-Goals」；[PROJECT_LOGIC](../PROJECT_LOGIC.md) §10.1–10.2、§7.4b；[UI_ARCHITECTURE](../UI_ARCHITECTURE.md)「Authoritative Roots」至「Migration Rule」各策略及「Flip A Coin UI Baseline」；[FRAMEWORK](../FRAMEWORK.md) §8 规则 42、4–6、16–19、24–28、30、32–36、39–40；实测时 [MCP_TESTING](../MCP_TESTING.md)「运行时权威」「StudioTestBridge」「清理清单」。
- ValidationBudget: 每个子任务一次格式、lint、框架静态、diff 和状态矩阵检查；映射或树变更检查 Rojo 构建。集成后复跑全差异及下列 MCP 场景。
- OwnerInteractionBudget: 15 分钟
- RuntimeRounds: 1（Owner 试玩）

## Goal

新玩家能看清硬币落地、理解收益并自行完成第一次升级，随后能在同一套界面内自由翻币、换装和重生。手机、平板、电脑与手柄均能完成核心操作。

## Scope

### Phase 0 审批摘要

**供 Owner 审阅的完整默认方案**：按[版本设计](../THE_LUCK_UPDATE.md#统一视觉与资产)采用温暖卡通酒馆、英文正式文案。迁移 Studio 视觉根，重用现有 Controller，重建 HUD、导航、常规装备窗口和辅助界面。基础教学只引导翻币与首次升级，之后提供可忽略的重生目标。保留真实的服务端进度、商品、价格、概率、升级公式与重生节奏。新图集本地制作和检查，优先接入项目已有可用资源，不自动上传或发布。需要上传时列出缺口和归属供 Owner 单独授权。

审批对象包括 A–E、AC-1 至 AC-7 和下方试玩表。尚未批准。执行方按[一句话入口](../THE_LUCK_UPDATE.md#从一句话开始)核对差异。Owner 如已看过本提案并要求「实现 Goal1」，记录这条明确批准，进入正式契约与分解步骤；范围变化需单列，不能自行扩大授权。

### 玩家路径与布局

~~~text
桌面   Cash · Streak       下一目标 / 进度             Collection · Rebirth · Boosts · Settings
                           通知安全带
                        [ 桌面与抛币轨迹 ]
                          落币结果                       Value   Combo
                      [ FLIP ]  [ Auto ]               Speed   Luck

手机   Cash · Streak       单行目标                     图标入口 / 更多
                         短时通知（避开系统栏）
                        [ 硬币可视区 ]
                  [ FLIP ]  [ Auto ]                   紧凑 2×2 升级区

收藏   余额    Coins / Desk Setups / Chairs    All / Owned / Unowned    关闭
       可滚动商品卡                         当前装备 → 选中商品差值    Buy / Equip / Equipped

重生   当前 Cash → 重生后 Cash    持有 RP + 本次获得    重置 / 保留
       确认操作与未达条件提示       Coin Spread 1 → 2    其他永久升级
~~~

窄屏将商品详情放入选中项的详情层，关闭后恢复原筛选、滚动和焦点。目标只占一行，通知与目标冲突时暂时收起目标。FLIP 的可见按键提示随输入设备变化。图标配英文短标签或可读取的名称，不依赖悬停。升级卡直接解释每次正面收益、连胜增益、翻币间隔、可见正面概率，显示价格与当前等级。手柄聚焦和触屏都能在花钱前读取变化。禁止暴露隐藏保护或自行估算未知加成。

### 实例迁移与接口

| 已核对入口 | 目标与行为 |
|---|---|
| StarterGui.Main 的 uiController、uiClient、ContextActionMgr | UIRuntime 下保留一个控制器、启动入口和输入绑定。按真实映射迁移脚本与元数据 |
| Main.Elements.CoinFlipHUD、Main.Buttons.CoinFlipMenu、现有 Topbar 入口 | UIRoot.Persistent 放导航，Scene 放入座 HUD，Overlay 放轻提示。FLIP、Auto 和控制器焦点只绑定一次 |
| Main.Frames.Shop / Inventory | Windows.Collection；旧 Shop 与 Inventory 引导调用定位相同稳定商品键，分别进入浏览和已拥有状态 |
| Main.Frames.Rebirth / Boosts / Settings / StudioQA / Mask | 对应 Windows，遮罩归 Overlay。StudioQA 仅 Studio 使用。Boosts 与普通商品分开 |
| Notifications、ToolTips、Templates、OpeningUI、Teleport | 通知和提示保留独立生命周期，保留头顶模板。仅把已确认的全屏背景迁入 UIFullscreen。未确认依赖的资产原位保留 |

先保存可复原的 Studio 路径、属性和引用清单，新视图在不渲染的暂存区组装。按 [UI 迁移规则](../UI_ARCHITECTURE.md#migration-rule) 指定策略、SafeArea 和绑定入口。按批核验后一次切换启动入口，只有新树生效。若失败，回到切换前的映射、绑定和 Studio 父级及 Enabled 状态，核验旧路径可玩；不得清除 Owner 资产或以 Git 还原替代 Studio 恢复。

### 子任务及推进信号

下表系统路径相对 `src/ReplicatedStorage/Systems/`。获批后 A–E 依次建立 `GOAL-001-01.md` 至 `GOAL-001-05.md` 缩略子契约，按 [Phase 0](../workflows/GOAL.md#phase-0--decompose-and-show-the-plan) 回链。Studio 树按叶视图划分，父容器由 A 管理。共享文件只有一个写入者，后续发现遗漏先补所有权。暂存阶段每批按 UI 工作流测布局、单独预览和 Play 冒烟，E 再测完整运行时。不得提前启用第二份交互绑定。

| 顺序 | 唯一写入范围 | 风险 | 下一步的可观察条件 |
|---|---|---|---|
| A 视觉和壳层 | Studio 新根、容器、通用样式、图集、导航、遮罩、Notifications 与 ToolTips 视觉 | medium | 图标清单、路径映射、恢复快照齐备；多设备预览不冲突，旧游戏可启动 |
| B HUD 与引导 | Studio Scene 下 CoinFlipHUD、Overlay 下引导、目标、结果与双币提示 | medium | 首次、攒钱、可重生、双币、长数字各态均能辨认，落点无遮挡 |
| C 收藏与增益 | Studio Windows.Collection、Boosts 和各自内嵌模板 | medium | 空、未拥有、已装备、不可负担、长列表、换分类、窄屏详情预览通过 |
| D 重生与辅助窗口 | Studio Windows.Rebirth、Settings、StudioQA | medium | 重生前后、RP 不足、满级、关闭与手柄焦点布局可验证 |
| E 原子切换与交互 | 下方明确的运行时文件、现有 Main 启停与迁移、必要 Rojo 映射 | high | 新树单独运行，完整 AC 回归和高风险独立审查通过后才进入总自审 |

E 独占 `src/StarterGui/Main/` 到 `src/StarterGui/UIRuntime/` 的脚本迁移、必要的 `default.project.json`、`GuiSystem/init.lua` 及 CoinFlipSystem、EcoSystem、RebirthSystem、SettingSystem、AnnouncementSystem、CharacterSystem、PlayerSystem、TestSystem 的 `ui.lua`。按活跃引用扫描确认是否需要同属 E 的 `StudioTestBridge.lua`、`EffectSystem/init.lua`。先核对实际调用者，避免批量替换未注册系统。主实现者专管契约、索引、交接和实现后的 UI_ARCHITECTURE / PROJECT_LOGIC 事实校准。

**交互约束**　沿用 CoinFlipSystem 的状态和 Presets 计算，基础教学结束只放开表现，不把 v4 的 rebirthDone、coinPurchased、coinEquipped、completed 或 funnel step 伪造为已发生。首次升级非 Value 也不困住玩家。整合 EcoSystem 的 RequestShopPurchase / RequestEquipItem 与 RebirthSystem 的预览和请求，确认前核对选中项，处理中防重入，拒绝或切页后按最新权威数据刷新。窗口打开时停止 Auto，关闭后不擅自恢复。Controller 不依赖玩法系统。

## Out Of Scope

- 新经济、永久能力、字段迁移、漏斗改义、付费商品创建、收据处理、额外远程接口、全套新 VFX、图鉴奖励和正式发布。
- 不删未知的 Main.ModuleScript、BreakTextures、旧系统资产或使用中的 Studio 模板。发现必须改服务端语义才能实现某项时，先把影响和选择反馈到 Phase 0。

## Acceptance Criteria

- [ ] AC-1 根迁移后首次加入、重生角色、开关窗口两次均无旧 Main 无限等待、重复 HUD、重复绑定和残留遮罩。StudioQA 在正式模式不可见。
- [ ] AC-2 每次有效输入只发起一次动作。FLIP、Space、R2、Auto、Y 及四项升级可用。级别、价格、满级、资金不足与预览匹配权威结果，基础概率与实际结算口径区分明确。
- [ ] AC-3 新号、途中重进、已完成引导三种状态符合玩家路径。首次升级后可自由翻币和切页，进度随花费更新，落点和属性无遮挡。未实际重生或购买时对应事实不前进。
- [ ] AC-4 三类商品在单页可筛选、对比、购买和装备。切页、重复输入、余额不足与已有商品不会误买、误装或重复扣费。余额、总加成和实际装备一致，旧引导定位正确。
- [ ] AC-5 重生前明确重置与保留、RP 和首级双币价值；确认后 Cash、RP、永久树和实际币数吻合。设置仍生效，Boosts 不混入普通商品，关闭后焦点可回到入口。
- [ ] AC-6 四档设备的关键视图和状态均有截图与边界记录。无上栏盖通知、Chair 压总加成、提示越界、标签截断、重叠热区。真实指针、触控和手柄分别记录命中、返回、滚动和焦点证据。
- [ ] AC-7 交付改前后对比、生成资源及未集成清单、恢复步骤、Studio 变更和 Goal2 接口。完成 Owner 试玩、修复与独立复核，逐项记录结果。

## Validation

### Required Cheap Checks

- [ ] BOOTSTRAP 的 StyLua、Selene、framework-check、git diff --check；实例树和映射变更做临时 rojo build。对照活动注册和全仓 Main 引用，检查已迁移路径、输入绑定与资产归属。
- [ ] 枚举引导状态、升级不足与满级、重复购买、迟到响应、窗口互斥、重生前后和已购未装备的转换。比对经济配置及存档字段差异。
- Result / Evidence: Not Verified，规划阶段未实施。

### Conditional Runtime Checks

- [ ] Studio MCP 查目标 Place 与 Edit 状态。Rojo 短脚本注释出现、撤回均确认。保存 Owner 测试基线。用项目 QA 的 freshRun、upgradeReady、rebirthReady、coinSpreadReady、multiCoin2、notificationPriority、longSession 分别验证对应风险。单独核实无藏品和已有藏品两种开局。
- [ ] 小屏横屏、刘海横屏、4:3 平板、16:9 桌面逐项检查真实布局、TextBounds、可点击区域、通知和手柄焦点。设备列表实时读取，记录实际设备与安全区。模拟器截图不能证明触控，桥接回调不能证明输入命中。
- [ ] 清理测试状态并复核，停止本轮 Play 与模拟，记录 Studio 资产差异。若触及持久化或重进，Owner 账号真实存储 Stop → Play，确认没有 DebugData 覆写。记录提交、客户数、同步、步骤、预期与实际结果。

### Exceptional Owner-Run Checks

- GOAL Phase 3，1 人 1 客户端，15 分钟内。判断首局遮挡、升级可读性、节奏和美术体验，自动边界检测无法证明主观感受。入座 → 首翻 → 首升 → 换装 → 重生 → 双币 → 开关 Auto。提交 [试玩表](../workflows/GOAL.md#phase-3--owner-play-session)，完成或遇阻即停。
- 表内维度为翻币节奏、正面与连胜感、升级速度、首次重生时机、双币兴奋度，另记文字可读性、教学干扰和移动端误触。具体问题附设备、步骤、期望和实况。

## Actual Changed Files

- 尚未实施。草案创建归 TASK-002。后续分别登记 Git 路径和 Studio 实例。

## Decisions / Deviations

- 既有 Main 依赖涉及多个系统。将可编辑视图分批制作，所有跨系统路径在 E 一次切换，避免半迁移启动。首次升级后的目标展示与服务端完整引导里程碑分离。

## Handoff / Next

- Owner 入口为 **实现 Goal1**。按上方 Phase 0 审批摘要执行。结束时移交实际视图和通知接口给 [Goal2](GOAL-002.md)，商品状态与模板给 [Goal3](GOAL-003.md)。

## Review / Acceptance

- AcceptedBy: 待审
- AcceptedCommit: 未提交
- AcceptanceDisposition: 全部 AC 为 Not Verified
- Owner-Deferred Items: None
- Evidence: 尚无实施证据
