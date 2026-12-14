# TASK-002 · The Luck Update 版本规划与三个 GOAL 草案

- Status: commit_pending
- Priority: P0
- Source: user
- Owner / Session: Codex，2026-12-14，文档交接
- Branch: main
- Base Commit: c46c11178f03454d21e4e6bcbf3b12057a4c90eb
- Depends On: None
- Conflicts With: None
- AcceptanceMode: ai
- Risk: low（仅项目规划与索引）
- Verifier: implementer
- ReviewFocus: 每条短指令是否唯一定位到正确切片；是否分清规划、审批和实装证据。
- RequiredEnvironment: 工作区与 Git，Studio MCP Edit 只读 0 客户端，无同步写入。体验观察来自此前同会话单客户端测试。
- RequiredContext: [任务模板](TASK_TEMPLATE.md) 的字段与编号、[README](../../README.md)「核心定位与玩法设计」「产品 Non-Goals」、[PROJECT_LOGIC](../PROJECT_LOGIC.md) §7.4a–c、§8.4、§9.4、§10.1–2、[UI_ARCHITECTURE](../UI_ARCHITECTURE.md)「Flip A Coin UI Baseline」、[FRAMEWORK](../FRAMEWORK.md) §8 规则 26–30、40、42。
- ValidationBudget: Markdown 路径与锚点、模板字段、索引映射、源路径、空白及 Git 差异各一次
- OwnerInteractionBudget: 0 分钟
- RuntimeRounds: 0

## Goal

让新会话从 Owner 的「实现 Goal1」定位到已呈现的首期方案，保留后续两期独立校准、试玩与审查的空间。

## Scope

版本总规划、三个顺序 GOAL 提案、工作区短指令入口、文档任务交接。Owner 追加确认独立编号，先修改 CentralRules 通用契约规则，再镜像到本项目并统一规划文件名。

## Out Of Scope

游戏代码、Studio 资产、上传、提交、为 Owner 批准或冻结任一实施契约。

## Acceptance Criteria

- [x] AC-1 Pass：启动文档和任务索引将三条指令分别映射到 GOAL-001、GOAL-002、GOAL-003，三者均为 idea。
- [x] AC-2 Pass：版本规划区分现有事实与候选设计。首期提供布局、迁移、写入边界和逐项验收。后续两期有风险、依赖、验证和 Owner 反馈维度。
- [x] AC-3 Pass：本项目十份 Markdown 及 CentralRules 四份 Markdown 的路径、锚点、编号、模板字段、规则同步与空白检查通过。

## Validation

### Required Cheap Checks

- [x] 核对注册、配置、schema 和 Studio.Main 实例。核对三条短指令、契约元数据、文档链接、标题、表格和空白，执行 git diff --check 并另查未跟踪文件。
  - Result: Pass
  - Evidence: 以 Base Commit 为源码参照，CentralRules 基线 `883a84a73de92d8309946fe7b50852027d97ca24`。两库 git diff --check、项目 framework_tool.py check、编号及文档检查通过。GOAL-001 至 GOAL-003 均未进入实施。

### Conditional Runtime Checks

- 编辑态只读确认目标为 Flip A Coin、Main.Elements.CoinFlipHUD、Main.Frames、Notifications 和 ToolTips。未修改 Place 或重复 Play。

### Exceptional Owner-Run Checks

- None

## Actual Changed Files

Flip A Coin（本任务规划及其编号调整）

- `AGENTS.md`
- `docs/tasks/TASK_TEMPLATE.md`
- `docs/workflows/GOAL.md`
- `docs/BOOTSTRAP.md`
- `docs/TASK_STATE.md`
- `docs/THE_LUCK_UPDATE.md`
- `docs/tasks/TASK-002.md`
- `docs/tasks/GOAL-001.md`
- `docs/tasks/GOAL-002.md`
- `docs/tasks/GOAL-003.md`

CentralRules（项目中立规则与种子索引，未改动空队列）

- `../CentralRules/AGENTS.md`
- `../CentralRules/docs/tasks/TASK_TEMPLATE.md`
- `../CentralRules/docs/workflows/GOAL.md`
- `../CentralRules/docs/TASK_STATE.md`

## Decisions / Deviations

- Owner 明确要求预建三个规划文件。以 idea 表示 Phase 0 草案，获批后原地完善为正式契约，避免重复建档。TASK-002 拥有这批初始文本；若先启动 Goal1，再次修改索引与 GOAL-001 的实施记录归 Goal1，交接时区分两者。
- MCP_TESTING 的业务 QA 一段写作 coinSpread，基线 [TestSystem/Presets](../../src/ReplicatedStorage/Systems/TestSystem/Presets.lua) 实际为 coinSpreadReady，首期按源码名称测试。未对规划以外的文档作清理。

## Handoff / Next

- Owner 选择提交时补录本任务锚点。可直接按[任务索引](../TASK_STATE.md)进入 Goal1。

## Review / Acceptance

- AcceptedBy: 待 Owner 记录提交
- AcceptedCommit: 未提交
- AcceptanceDisposition: commit_pending
- Owner-Deferred Items: None
- Evidence: 上述文档检查。新会话的模型行为和未来游戏效果不在本次验收范围。
