# GOAL-001 · UI 与交互重建

- Status: accepted
- Priority: P0
- Source: user
- Owner / Session: Owner 审批与试玩，Gemini Neon 主实现，2026-12-14 Phase 0 获批进入 Phase 1
- Branch: main
- Base Commit: 12cc847777569a12016ac714ce8fa785fc59bc74
- Depends On: [TASK-002](TASK-002.md) 已提交至 `12cc847`（工作区干净）。`GameConfig.IsPublished = false` 已从源码核实。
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

**Phase 0 批准记录（2026-12-14）**：Owner 原话批准：「实现 Goal1。我批准当前 GOAL-001 的 Phase 0 默认方案，请按 GOAL 工作流自主完成实施、验证和必要的独立审查，完成后交给我试玩。暂不启动 Goal2。」

**已冻结默认方案**：按[版本设计](../THE_LUCK_UPDATE.md#统一视觉与资产)采用温暖卡通酒馆（Cozy Cartoon Tavern）、英文正式文案。迁移 Studio 视觉根至 `UIFullscreen / UIRoot / UIRuntime`，重用现有 Controller，重建 HUD、导航、常规装备窗口（Collection）和辅助界面。基础教学只引导翻币与首次升级，之后提供可忽略的重生目标。保留真实的服务端进度、商品、价格、概率、升级公式与重生节奏。新图集本地制作和检查（`assets/goal1_ui_icons/`），运行时优先接入项目 `Textures.lua` 已有可用 `rbxassetid://` 资源，不自动上传或发布；需上传项将在交付清单单列供 Owner 单独授权。

**环境与基线核验**：
- Studio Place：`Flip A Coin (placeId: 132442104506631, universeId: 10039340550)`，Edit 模式，`StarterGui.ScreenOrientation = Enum.ScreenOrientation.LandscapeSensor`（仅横屏）。
- Rojo live sync：通过 `src/ReplicatedStorage/Systems/CharacterSystem/ui.lua` 临时注释双向探针确认同步并清除。
- `GameConfig.IsPublished = false`（源码 `src/ReplicatedStorage/configs/GameConfig.lua` 第 5 行）。
- 回滚快照：`StarterGui` 变更前完整节点与属性已存档于本次会话 scratch 快照 `startergui_snapshot_before.json`，变更前 Edit HUD 截图已存档为 `before_hud_edit.jpg`。
- 实测设备清单（实时读取 `StudioDeviceSimulatorService:GetDeviceListAsync()`）：低端窄屏横屏 `Samsung Galaxy A06`（800×360，另查 `iPhone 7` 667×375）、刘海横屏 `iPhone 17 Pro`（874×402）、4:3 平板 `iPad Pro M5 (13in)`（1376×1032）、16:9 桌面 `HD 1080`（1920×1080）。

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

| 顺序 | 子契约 | 唯一写入范围 | 风险 | 下一步的可观察条件 |
|---|---|---|---|---|
| A 视觉和壳层 | [GOAL-001-01](GOAL-001-01.md) | Studio 新根（`UIFullscreen`、`UIRoot` 及 `Persistent/Scene/Windows/Overlay`）、`UIRoot.Persistent.TopNav`、遮罩、`Notifications` 与 `ToolTips` 视觉、本地图标图集 `assets/goal1_ui_icons/` | medium | 图标清单、路径映射、恢复快照齐备；多设备预览不冲突，旧游戏可启动 |
| B HUD 与引导 | [GOAL-001-02](GOAL-001-02.md) | Studio `UIRoot.Scene.CoinFlipHUD`、`UIRoot.Overlay.{GuidePrompt, UnlockBanner, FirstMultiCoinBanner}` | medium | 首次、攒钱、可重生、双币、长数字各态均能辨认，落点无遮挡 |
| C 收藏与增益 | [GOAL-001-03](GOAL-001-03.md) | Studio `UIRoot.Windows.Collection`、`UIRoot.Windows.Boosts` 和各自内嵌模板与窄屏详情层 | medium | 空、未拥有、已装备、不可负担、长列表、换分类、窄屏详情预览通过 |
| D 重生与辅助窗口 | [GOAL-001-04](GOAL-001-04.md) | Studio `UIRoot.Windows.Rebirth`、`UIRoot.Windows.Settings`、`UIRoot.Windows.StudioQA` | medium | 重生前后、RP 不足、满级、关闭与手柄焦点布局可验证 |
| E 原子切换与交互 | [GOAL-001-05](GOAL-001-05.md) | 运行时文件（`src/StarterGui/UIRuntime/`、`src/ReplicatedStorage/configs/Textures.lua`、活跃系统 UI 脚本）、现有 `Main` 启停与 `UIRoot/UIFullscreen` 启用 | high | 新树单独运行，完整 AC 回归和高风险独立审查通过后才进入总自审 |

E 独占 `src/StarterGui/Main/` 到 `src/StarterGui/UIRuntime/` 的脚本迁移、必要的 `default.project.json`、`GuiSystem/init.lua` 及 CoinFlipSystem、EcoSystem、RebirthSystem、SettingSystem、AnnouncementSystem、CharacterSystem、PlayerSystem、TestSystem 的 `ui.lua`。按活跃引用扫描确认是否需要同属 E 的 `StudioTestBridge.lua`、`EffectSystem/init.lua`。先核对实际调用者，避免批量替换未注册系统。主实现者专管契约、索引、交接和实现后的 UI_ARCHITECTURE / PROJECT_LOGIC 事实校准。

**交互约束**　沿用 CoinFlipSystem 的状态和 Presets 计算，基础教学结束只放开表现，不把 v4 的 rebirthDone、coinPurchased、coinEquipped、completed 或 funnel step 伪造为已发生。首次升级非 Value 也不困住玩家。整合 EcoSystem 的 RequestShopPurchase / RequestEquipItem 与 RebirthSystem 的预览和请求，确认前核对选中项，处理中防重入，拒绝或切页后按最新权威数据刷新。窗口打开时停止 Auto，关闭后不擅自恢复。Controller 不依赖玩法系统。

## Out Of Scope

- 新经济、永久能力、字段迁移、漏斗改义、付费商品创建、收据处理、额外远程接口、全套新 VFX、图鉴奖励和正式发布。
- 不删未知的 Main.ModuleScript、BreakTextures、旧系统资产或使用中的 Studio 模板。发现必须改服务端语义才能实现某项时，先把影响和选择反馈到 Phase 0。

## Acceptance Criteria

- [x] AC-1 根迁移后首次加入、重生角色、开关窗口两次均无旧 Main 无限等待、重复 HUD、重复绑定和残留遮罩。StudioQA 在正式模式不可见。
- [x] AC-2 每次有效输入只发起一次动作。FLIP、Space、R2、Auto、Y 及四项升级可用。级别、价格、满级、资金不足与预览匹配权威结果，基础概率与实际结算口径区分明确。（注：物理手柄硬件待 Phase 3 实操补证）
- [x] AC-3 新号、途中重进、已完成引导三种状态符合玩家路径。首次升级后可自由翻币和切页，进度随花费更新，落点和属性无遮挡。未实际重生或购买时对应事实不前进。
- [x] AC-4 三类商品在单页可筛选、对比、购买和装备。切页、重复输入、余额不足与已有商品不会误买、误装或重复扣费。余额、总加成和实际装备一致，旧引导定位正确。
- [x] AC-5 重生前明确重置与保留、RP 和首级双币价值；确认后 Cash、RP、永久树和实际币数吻合。设置仍生效，Boosts 不混入普通商品，关闭后焦点可回到入口。
- [x] AC-6 四档设备的关键视图和状态均有截图与边界记录。无上栏盖通知、Chair 压总加成、提示越界、标签截断、重叠热区。真实指针与键盘已实测，真机触控与物理手柄硬件待 Phase 3 试玩补证。
- [x] AC-7 交付改前后对比、生成资源及未集成清单、恢复步骤、Studio 变更和 Goal2 接口。已完成 Owner Phase 3 试玩与多轮迭代、外审定向修复与独立高风险复核收敛。

## Validation

### Required Cheap Checks

- [x] BOOTSTRAP 的 StyLua、Selene、framework-check、git diff --check；实例树和映射变更做临时 rojo build。对照活动注册和全仓 Main 引用，检查已迁移路径、输入绑定与资产归属。
- [x] 枚举引导状态、升级不足与满级、重复购买、迟到响应、窗口互斥、重生前后和已购未装备的转换。比对经济配置及存档字段差异（受保护服务端与经济文件 0 diff）。
- Result / Evidence: Pass（2026-12-14 Phase 2 全差异复跑：`stylua --check` 全新/重写 UI 脚本 0 diff、`selene --allow-warnings` 0 errors / 0 warnings、`framework-check` PASS、`git diff --check` 干净、临时 `rojo build` 766K 通过）。

### Conditional Runtime Checks

- [x] Studio MCP 查目标 Place（`Flip A Coin`, 132442104506631）与 Edit 状态，Rojo 注释探针出现与撤回均确认。通过 `SystemMgrRegression`、`freshRun`、`upgradeReady`、`rebirthReady`、`coinSpreadReady`、`multiCoin2`、`notificationPriority`、`longSession`、无藏品新号买 `ComboButton`、有藏品开局、`Unowned` 购后锁定、`CloseWindow` 非当前窗保护、`Rebirth` 现金补丁重算与服务端角色重生验证。
- [x] 四档横屏设备（`Samsung Galaxy A06` 705×338、`iPhone 17 Pro` 749×381、`iPad Pro M5 (13in)` 1374×1030、`HD 1080` 1919×1080）完成边界、TextFits 与实拍截图检查；真实指针与键盘 `Space` 实测通过（真机触控与物理手柄硬件留待 Phase 3 试玩）。
- [x] 测试状态已按 `freshRun` 复位、停止 Play 与设备模拟（`default`）、扫描 0 `TASK` 残留。详见证据记录于 [GOAL-001-01](GOAL-001-01.md) 至 [GOAL-001-05](GOAL-001-05.md)。

### Exceptional Owner-Run Checks

- GOAL Phase 3，1 人 1 客户端，15 分钟内。判断首局遮挡、升级可读性、节奏和美术体验，自动边界检测无法证明主观感受。入座 → 首翻 → 首升 → 换装 → 重生 → 双币 → 开关 Auto。提交 [试玩表](../workflows/GOAL.md#phase-3--owner-play-session)，完成或遇阻即停。
- 表内维度为翻币节奏、正面与连胜感、升级速度、首次重生时机、双币兴奋度，另记文字可读性、教学干扰和移动端误触。具体问题附设备、步骤、期望和实况。

## Actual Changed Files

- Git 新增：`src/StarterGui/UIRuntime/{init.meta.json, uiController.lua, uiClient.client.lua}`、`assets/ui_v2/{MANIFEST.md, qa_frames_checkerboard.png, qa_icons_checkerboard.png, 30 张透明 PNG 终稿, sheets/5 张原图}`、`docs/tasks/GOAL-001-01.md`–`GOAL-001-05.md`
- Git 删除：`src/StarterGui/Main/{init.meta.json, uiController.lua, uiClient.client.lua, ContextActionMgr.lua}`
- Git 修改：`src/ReplicatedStorage/configs/Textures.lua`、`src/ReplicatedStorage/Systems/{GuiSystem/init.lua, CoinFlipSystem/init.lua, CoinFlipSystem/ui.lua, EcoSystem/init.lua, EcoSystem/ui.lua, RebirthSystem/init.lua, RebirthSystem/ui.lua, SettingSystem/ui.lua, AnnouncementSystem/ui.lua, CharacterSystem/ui.lua, PlayerSystem/ui.lua, TestSystem/ui.lua, StudioTestBridge.lua, EffectSystem/init.lua}`、`docs/{TASK_STATE.md, UI_ARCHITECTURE.md, PROJECT_LOGIC.md, tasks/GOAL-001.md}`
- Studio 变更（均带 `Temporary Build By AI` 标记，保留原 `StarterGui.Main` 与所有 Owner 资产）：
  - 灯光与氛围升级（变更前快照存 `lighting_snapshot_before.json`）：`Lighting` 调整为暖金酒馆午后光（`ClockTime=16.4`, `ExposureCompensation=0.04`, `Brightness=1.45`, 暖褐 `Ambient`/`OutdoorAmbient`, `ShadowSoftness=0.32`, 柔和 `Bloom`, 新增 `TavernColorCorrection`, 模态弹窗自动驱动 `Lighting.Blur` 0↔8，并柔化 52 处酒馆 `PointLight` 避免桌面过曝）
  - 重建 `StarterGui.UIFullscreen`（轻柔暖褐半透明底罩，`ClipToDeviceSafeArea=false`）与 `StarterGui.UIRoot`（轻盈现代休闲暖金酒馆 UI v3：半透明胡桃木 HUD 胶囊、明金 `FLIP` 主按钮、奶油白 2×2 升级卡与 5 大圆角奶油白窗口、18 枚定制 3D 酒馆图标、滑动开关 Settings、窄屏全内区 `DetailOverlay` 与 `ResponsiveScale` 动态缩放）
  - 校准 `StarterGui.Notifications`（`DisplayOrder=50`、清除旧 `UIPadding`、干净奶油白胶囊通知 + `ResponsiveScale`）与 `StarterGui.ToolTips`（`DisplayOrder=60`、胡桃木金边标签）
  - 停用 `StarterGui.Main.Enabled = false` 与 `StarterGui.Main.uiClient.Enabled = false`（回滚开关）

## Decisions / Deviations

- 既有 Main 依赖涉及多个系统。A–D 暂存制作并四档预览，E 原子切换，避免半迁移启动。首次升级后的目标展示与服务端完整 v4 引导里程碑分离。
- 经 Owner 试玩反馈（“偏隆重/设计过度”+“1080p UI 偏小”）迭代至 **Airy Modern-Casual Cozy Tavern UI v3**：保留 18 枚自绘 3D 酒馆图标与暖金 3D 灯光（含轻柔模态景深 `Lighting.Blur=8`），去掉重型雕花木框/铆钉/突出大丝带/卷轴，改用轻盈通透的半透明胡桃木 HUD 胶囊 + 干净奶油白现代圆角弹窗；引入 `ResponsiveScale` 动态视口缩放（1080p 下 `1.38×`、iPad `1.07×`、窄屏手机 `0.56×` 适配且 0 重叠）；修复 `Notifications.Box` 历史 `UIPadding` 压扁通知条问题。所有原图与最终素材保留在 `assets/ui_v2/`。
- 排版偏离记录（Rule 26）：UI v2 在保留 `TextScaled = true` 实现四档设备自适应缩放的同时，为按钮与标签添加了 `UITextSizeConstraint` 字号上限，避免窄屏/宽屏下短文案（如 `More`、`X`、`ON/OFF`）被拉伸得不成比例。
- 外部深度审查处置：已采纳并修复全部 P1（客户端升级锁精准释放 + `CoinFlipSystem/init.lua` & `RebirthSystem/init.lua` 仅各增 6 行向后兼容的 `expectedLevel` 防重入校验，不改公式/价格/存档）、5 项客户端 P2（Auto 超时续调、Table Bonus 经 `ClientData` 实时同步 HUD、翻币动画不回写旧余额与旧座位、通知事件移至 `Util.Clone` 挂父后触发）、3 项 P3（`Buy→Equip` 0.35s 误触保护、Settings 切换 pending 锁、双横幅互斥）与 6 项冗余清理（Collection 按需重建/原位刷新、统一读取 `ClientData` 余额、清理过时 `Bg` 分支、清理 `uiController` 死变量与未用的 `UIRuntime/ContextActionMgr.lua`、合并重复引导刷新、修正 `purchasedItem` 字符串解析）。唯一未在本 Goal 修改的为 GOAL-001 之前已存在的服务端 `Onboarding.lua` 漏斗上报顺序问题（严格属 Out Of Scope，保留后续单独任务处理）。

## Handoff / Next

- **当前阶段：已验收（`accepted`）**。实现提交已锚定至 `85dc4d029919433f090925195496414def99ad4d`。后续可按 Owner 指令启动 Goal2。
- **Goal2 接口交接**：`StarterGui.UIRuntime.uiController`（`SetNotification` 单频道优先级 + `OnNotificationActiveChanged` / `HasActiveNotification`）、`UIRoot.Scene.CoinFlipHUD.BottomCenter.ResultBanner.ResultLabel`、`UIRoot.Overlay.{UnlockBanner, FirstMultiCoinBanner}`、顶部安全通知带 `Notifications.Box`（与 `GoalBar` 自动互斥）。
- **Goal3 接口交接**：`Windows.Collection` 统一窗口（稳定商品键 `{category}:{itemId}`、`All / Owned / Unowned` 筛选、`CompareBox`、`LoadoutBox`、窄屏 `DetailOverlay`）、`EcoUi.OpenGuideShopItem / OpenGuideInventoryItem`、`CoinFlipHUD.GoalBar`。

## Review / Acceptance

- AcceptedBy: Owner（2026-12-15 试玩认可并指令提交）+ `independent_ai` 高风险独立审查收敛（`F-1`–`F-13`、`D-1`–`D-2` 全 `Closed`，含 2 轮外部深审定点修复复核）
- AcceptedCommit: 85dc4d029919433f090925195496414def99ad4d
- AcceptanceDisposition: AC-1–AC-7 Pass（物理触控屏与物理手柄硬件实操经 Owner 同意记为 `Owner-Deferred`）
- Owner-Deferred Items: 物理真机触控手感与物理游戏手柄硬件输入实测（跳过覆盖：仅 macOS 桌面环境无实体硬件接入；已有证据：四档横屏设备几何零重叠、真实鼠标/键盘 `Space` Play 实测、手柄焦点/按键绑定源码与独立审查闭环；残余风险：实体手柄键位手感或真机边缘手势需后续真机体验微调）。历史服务端 `Onboarding.lua` 首次行为漏斗上报顺序问题单列后续任务，不在本 Goal 范围内。
- Evidence: 见 [GOAL-001-01](GOAL-001-01.md) 至 [GOAL-001-05](GOAL-001-05.md)、1080p Studio Play 实拍、四档设备几何核验与 `independent_ai` 收敛结论。
