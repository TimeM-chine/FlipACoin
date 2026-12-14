# FRAMEWORK

> Framework Version: 5.4（跨项目复制时同步此版本行；框架本体升级时 +1）

> 目的：描述 **SystemMgr 框架本身**——所有基于此框架的 Roblox 项目共享的机制、约定、编码习惯。**不写具体项目的业务**（那些在 `docs/PROJECT_LOGIC.md`）。
>
> 读取路由见 `AGENTS.md`「Default Read」：写或 review Luau 只读 §8 的相关规则，改框架机制时才读更多章节。框架本体升级（SystemMgr 接口、生命周期顺序、桥接规则等）**只改这里**，不写进 `PROJECT_LOGIC.md`。

## 0. Framework Contract Semantics

CentralRules 不包含可运行的项目源码，因此本文描述的是新项目采用的
**Normative Rule / reference contract**，不声明任何项目当前已经符合。

项目初始化后必须在自己的 Task 中对照实际入口、registry、schema 和源码，
再把结论标记为以下分类：

- **Verified Current Behavior**：已由该项目的源码或运行证据确认。
- **Normative Rule**：应达到的框架合同，不自动代表已经实现。
- **Known Deviation**：源码确认偏离合同；保留规则并记录 owner 决定，可另建
  非阻塞修复任务或明确接受剩余风险。
- **Unverified**：缺少源码、Studio、Team Test 或线上环境证据。

项目贡献通用改进回 CentralRules 时，只同步去除项目名称、业务、资产、测试日志
和提交信息后的规范；项目自己的审计状态与实现证据不得回流。

---

## 1. 目录约定

标准 Rojo 项目（`default.project.json`）下，通常是这几个根：

| 目录 | 作用 |
|---|---|
| `src/ReplicatedFirst/` | 启动阶段（加载屏、必要早期脚本） |
| `src/ReplicatedStorage/Systems/` | **框架系统本体**（`SystemMgr.lua` + 各系统目录） |
| `src/ReplicatedStorage/configs/` | 全局配置：`GameConfig`、`Keys`、`Types`、`DefaultData`、`DebugData` 等 |
| `src/ReplicatedStorage/ExcelConfig/` | （可选）Excel 导出的表驱动内容 |
| `src/ReplicatedStorage/modules/` | 共享工具：`ScheduleModule`、`TableModule`、`Util`、`TweenModule`、`Zone`、`Bezier` 等 |
| `src/ServerScriptService/` | 服务端入口（通常只有一个 `server.server.lua` 调 `SystemMgr.Start()`） |
| `src/ServerStorage/classes/` | 服务端类：`PlayerServerClass` |
| `src/ServerStorage/modules/` | 服务端模块：`DataManager`、`BillboardManager`、`GlobalDataModule` 等 |
| `src/ServerStorage/libs/` | 第三方库：`ProfileStore` 等 |
| `src/StarterGui/Main/` | UI 骨架 + `uiController.lua`（UI 辅助）+ `uiClient.client.lua` |
| `src/StarterPlayer/StarterPlayerScripts/` | 客户端入口（调 `SystemMgr.Start()`） |
| `src/StarterPlayer/StarterCharacterScripts/` | 角色挂载的本地脚本 |

具体项目的活跃目录、是否存在 `ExcelConfig` 等以 `PROJECT_LOGIC.md` 为准。

---

## 2. 入口与启动顺序

### 服务端
```lua
-- src/ServerScriptService/server.server.lua
local SystemMgr = require(ReplicatedStorage.Systems.SystemMgr)
local success, startError = SystemMgr.Start()
assert(success, startError)
-- 其后按项目需要初始化 GlobalData / Billboard / 定时任务
```

### 客户端
```lua
-- src/StarterPlayer/StarterPlayerScripts/client.client.lua
local SystemMgr = require(ReplicatedStorage.Systems.SystemMgr)
local success, startError = SystemMgr.Start()
assert(success, startError)
```

### 加载顺序

1. `SystemMgr.Start()` 按 `LoadOrder` 声明顺序串行完成 system bridge 安装和 `Init`。
2. 其余注册 system 按名称稳定排序后串行初始化；成功后才发布 readiness。
3. 服务端在全部 system ready 后只连接一次 `PlayerAdded / PlayerRemoving`，
   再处理已在服玩家。
4. 并发或重复 `Start()` 调用等待并复用同一次成功或失败结果，不重复初始化、
   lifecycle 连接或玩家进入流程。
5. 任一系统 `Init` 抛错或返回 `false` 时 `Start()` 返回 `false, startError`，
   状态置 `failed`：不再发布后续 readiness、不连接服务端 lifecycle、
   Client→Server dispatcher 拒绝全部请求。已成功 `Init` 的系统保持 `ready`
   （含已发布的 `IsLoaded`）且其副作用**不回滚**；失败系统为 `failed`，其后未到达的系统为 `not_started`。框架不
   自动重试，之后的 `Start()` 直接返回同一失败。

启动合同为 `register -> Init（依赖顺序） -> initialized -> Start -> ready`，
必须可等待、可报告失败且幂等；依赖 ready 的玩家逻辑只能在必需系统初始化
成功后运行。

### 启动状态查询与等待

`SystemMgr` 提供以下通用启动 API：

- `GetStartState()` 返回 `state, startError`。`state` 为
  `not_started`、`starting`、`ready` 或 `failed`；未完成时 `startError` 为
  `nil`，失败时包含启动错误。
- `AwaitStart(timeoutSeconds?)` 等待启动进入 `ready` 或 `failed`，返回
  `true, nil` 或 `false, startError`。在 `Start()` 尚未调用时同样等待；已
  settled 的状态立即返回。提供非负超时后，超时返回
  `false, "SystemMgr.AwaitStart timed out"`；负数表示不设超时。不得在
  正执行 `Start()` 的同一协程中同步调用，以免死锁。
- `SetErrorReporter(reporter?)` 替换框架受保护分发、被拒 remote 请求和生命周期
  路径的错误接收器；传入 `nil` 恢复默认 `warn` 行为。reporter 自身在受保护
  调用中执行，避免二次错误破坏框架。

---

## 3. `SystemMgr.lua`（框架中枢）

位置：`src/ReplicatedStorage/Systems/SystemMgr.lua`。**运行时对系统注册、桥接、生命周期的唯一权威。**

### 3.1 `systems` 表
```lua
local systems = {
  PlayerSystem = require(Replicated.Systems.PlayerSystem),
  -- 只有登记在这里的系统才会被加载
}
setmetatable(systems, mt) -- 未加载系统访问时返回安全代理并 warn
```
- **想启用一个系统**：在 `systems` 里 `require` 它。
- **想暂时禁用**：注释掉那一行（目录保留无所谓）。
- 访问未加载系统会得到一个每个方法都会 warn + 返回 nil 的代理，不会炸。

### 3.2 `LoadOrder`
```lua
local LoadOrder = { "PlayerSystem", "CharacterSystem" }
```
顺序语义见 §2「加载顺序」；后续系统可以依赖 `LoadOrder` 系统已经 ready。

### 3.3 桥接生成规则（`LoadSystem`）
服务端：遍历 system 的每个函数字段（除 `Init`、除 `localOnlyMethods` 里的），在 `system.Client[fn]` 挂 `FireClient` 包装；若 system 自行建了 `system.AllClients = setmetatable({}, System)`，也挂 `FireAllClients`。
客户端：把每个这样的函数挂到 `system.Server[fn]` 上做 `FireServer`。
末端：把原参数追加 `{ sysName, funName }` 作为定位信息，远端按 `systems[sysName][funName](systems[sysName], ...)` 调用。

RemoteEvent / UnreliableRemoteEvent 运行时作为 `SystemMgr.lua` 脚本的直接子级创建，客户端通过 `script:WaitForChild(...)` 等待。

服务端 remote dispatcher 必须让可靠和不可靠传输共用同一个验证边界，并在
调用前验证 Roblox 注入且仍在场的 Player、最终 envelope、已注册 system、
自有 callable method、system readiness、`localOnlyMethods` 和 lifecycle 名称。
目标解析使用 raw table lookup，不得让 safe proxy 参与授权判断。

桥接参数契约：

- `Server → Client` 的目标 `player` 只用于 `FireClient(player, ...)` 路由，
  不会作为业务参数传给客户端。客户端方法实际收到的前两个位置固定为
  `sender = nil, player = nil`，随后才是发送的 payload；客户端不得用该
  `player` 与 `LocalPlayer` 比较来过滤消息。需要携带玩家身份时，必须把
  `userId` 等字段显式放入 payload。
- `Client → Server` 的第一个 `player` 是 Roblox 在 `OnServerEvent` 注入的
  真实发送者，不是客户端可控 payload；服务端方法可以用它做身份、所有权
  和权限校验。
- `Client → Server` 到达形状：经生产 bridge 的调用为
  `method(self, Player, nil, payload...)`——客户端 bridge 在 payload 前补一个
  `nil` 占位，因此服务端方法的形参顺序固定为 `(sender, player, ...)`，与服务端
  内部调用 `(SENDER, player, ...)` 同形。伪造的 `FireServer` 可以把第二槽填成
  任意值（包括其他 Player），dispatcher 不检查该槽；业务方法**必须**用
  `Util.ResolveRequestingPlayer(sender, player)` 解析请求者：`sender` 为 Player
  且第二槽为 `nil` → 该 Player；`sender == SENDER` 且第二槽为 Player → 第二槽；
  其余返回 `nil`，方法应直接拒绝。不得把 `player` 形参当作已验证身份。
- 客户端 bridge 用 `{ ... }` 收集 payload，位置参数中的 `nil` 空洞不保证保留；
  可能为空的字段放进 payload table，而不是作为独立位置参数。

调用约定：

| 方向 | 写法 |
|---|---|
| Server → 单个 player | `self.Client:Fun(player, args)` |
| Server → 所有 players | `self.AllClients:Fun(args)` |
| Client → Server | `self.Server:Fun(args)` |
| 非关键高频广播 | 在 `args` 里写 `unreliable = true`，走 `UnreliableRemoteEvent` |

`unreliable` 标记读取自第一个 payload table（即上表中的 `args.unreliable`），不是 varargs 包装表。

### 3.4 `localOnlyMethods`
每个系统都应声明：
```lua
local System = { localOnlyMethods = { "SomeInternal" }, ... }
```

列表中的方法只在本地调用（内部调用与共享工具方法），不生成 Client、Server 或
AllClients bridge，伪造的 RemoteEvent 也无法触发。任何敏感操作都不得留在未受保护的方法上。

Lifecycle 方法 `Init` / `PlayerAdded` / `PlayerRemoving`
只能由 `SystemMgr` 编排，中央 dispatcher 和客户端代理生成都必须拒绝它们。

#### 显式 remote 方向目标

新建的 gameplay system 必须显式声明：

```lua
RemoteMethods = {
  ClientToServer = { "RequestAction" },
  ServerToClient = { "ActionChanged" },
}
```

两张表都是 allowlist：未声明或方向错误的方法不得生成 bridge，也不得由
dispatcher 调用。自动桥接兼容模式只对 `SystemMgr.lua` 中
`compatibilityRemoteSystems` 列出的系统生效：该表为空时，任何未声明
`RemoteMethods` 的注册系统在 `Start()` 期间被 `validateRemoteContract` 拒绝；
声明了 `RemoteMethods` 的系统必须同时从该表移除。`localOnlyMethods` 在两种
模式下都保护内部方法。

### 3.5 `SENDER`
- `SystemMgr` 生成的随机整数，挂 `SystemMgr.SENDER`。
- 由框架主动调起的方法（如 `PlayerAdded`）首参都是 `sender`；服务端实现**必须**判断：
  ```lua
  function System:PlayerAdded(sender, player, args)
    if IsServer then
      if sender ~= SENDER then return end
      ...
    end
  end
  ```
- 跨系统互相调用时，调用方把 `SENDER` 作为首参传入，被调方同样判断；这样外部伪造的 remote 进不来。

安全边界来自 Roblox 在服务端 RemoteEvent 回调首参注入真实 `Player`：客户端
不能占据该参数位置传入服务端的 `SENDER`，随机整数本身不是安全关键。因此
`sender ~= SENDER` 只保护实际执行该检查的服务端分支；它不保护漏写检查的
方法，也不替代合法 Client→Server 请求的参数、状态、所有权、频控和权限验证。
中央 dispatcher 负责统一的 caller、envelope、target、readiness、
`localOnlyMethods` 和 lifecycle 边界，业务方法仍负责自己的语义授权。

### 3.6 `IsLoaded`
- 服务端和客户端只在目标 system 的 `Init` 成功后置 `system.IsLoaded = true`。
- 客户端同样只在成功后创建 `Replicated.Systems[name].IsLoaded` Folder。
- 客户端接收 server event 时等待该 Folder；服务端 Client→Server dispatcher
  拒绝尚未 ready 的 system。
- `IsLoaded` 只表示系统级静态初始化完成，不表示本地玩家、Character、PlayerGui
  或 profile-backed `ClientData` 已经 ready。`Init` 不得依赖这些玩家级对象。

### 3.7 `PlayerAdded`/`PlayerRemoving` 编排（**顺序固定**）

进服（服务端）：
1. `DataManager`（自行监听 `Players.PlayerAdded`）先 `StartSessionAsync`，完成后给 `player` 挂 `profileLoaded` BoolValue。
2. `SystemMgr` 的本地 `handlePlayerAdded` 调用 `PlayerServerClass.GetIns(player, true)`；等待 `profileLoaded` 后再次确认 player 仍在 `Players` 且未进入 removing 状态。
3. `SystemMgr` 按初始化顺序同步调用已登记的 `PlayerAdded`。离场会先标记 removing，取消并等待正在执行的加入流程安全退出，再进入唯一一次 removal/cleanup 顺序；系统内的角色、profile 或资源等待也必须识别取消状态或设置明确上限。

离服（服务端）：
1. **先**按 `ListenMoving` 调已登记系统的 `PlayerRemoving`，再统一清理各 system 的 `players`/`tasks` player key（此时 profile 数据仍可写）。
2. **然后** `PlayerServerClass.PlayerRemoving(player)` 断开自持连接并清理服务端玩家实例。
3. **最后** `DataManager.PlayerRemoving(player)` 调用 `profile:EndSession()` 并移除内存引用；不得仅凭此顺序声明 ProfileStore 内部保存效果。

进服（客户端）：
1. `SystemMgr.Start()` 先让所有活动系统完成不依赖玩家/profile 的静态 `Init`。
2. `PlayerSystem.InitializePlayer` 收到首份 profile snapshot 后先调用
   `ClientData.InitData`。它是 Server→Client presentation，因此运行到客户端时
   `sender`/`player` 两个 legacy 槽均为 `nil`；本地生命周期必须显式传
   `Players.LocalPlayer`，不得转发 presentation 的 `player` 形参。
3. `SystemMgr.RunClientPlayerAdded` 同时等待“全部系统 `Init` 完成”和
   “`ClientData` 已初始化”两个条件，随后按系统初始化顺序只调度一次本地
   `PlayerAdded`。
4. UI、Character 连接、玩家输入循环和其他玩家级客户端状态只能从这次
   `PlayerAdded` 接线，UI 加载按 §4.3 / rule 43。Lifecycle 名称禁止生成 remote
   bridge；系统不得自行把 `PlayerAdded` 当 Server→Client remote 调用。

无论 system 是否定义 `PlayerRemoving`，框架都统一删除其 `players`/`tasks`
中的 Player 和 UserId key；定义了回调的 system 仍须在回调中清理模块局部
cache、连接或其他非标准命名状态。

失败合同（**调度一次 ≠ 成功一次**）：

- 服务端 `callPlayerLifecycle` 用 `xpcall` 包住每个系统的 `PlayerAdded` /
  `PlayerRemoving`；单个系统失败只经 `reportError` 上报，然后继续下一个系统，
  不重试、不回滚已执行系统。`PlayerAdded` 流程在玩家离场或取消时提前停止，
  `PlayerRemoving` 与缓存清理不受单系统失败影响。
- 客户端单次调度标记（`clientLifecyclePlayer`）在调用任何系统之前设置，因此
  即使某个系统的 `PlayerAdded` 抛错，本地 lifecycle 也不会再次运行；失败只通过
  `reportError`（默认 `warn`，可用 `SetErrorReporter` 接管）暴露。系统必须把
  自身 `PlayerAdded` 写成可在失败后由自己恢复的形状，不能指望框架重发。
- `GetSystemState(name)` 只反映 `Init` 结果（`not_started` / `initializing` /
  `ready` / `failed`），不反映 lifecycle 成败。

---

## 4. 单个系统文件布局

### 4.1 标准 5 件套
```
Systems/<YourSystem>/
  init.lua        # 桥接、生命周期、跨端入口
  Presets.lua     # 系统内常量、表驱动内容的聚合
  ui.lua          # 客户端渲染/本地输入
  Modules/        # 系统内逻辑拆分
  Assets/         # 系统专属资源（模型、特效、图片）
```
不是每个系统都需要全部 5 件；但**出现的部分请沿用这些名字**。复杂业务拆到 `Modules/` 或
`Presets.lua`，不要堆在 `init.lua`。

### 4.2 `init.lua` 顶部的规范顺序
```
-- services
-- requires
-- common variables   (IsServer, SENDER, SystemMgr, dataKey ...)
-- server variables   (PlayerServerClass, AnalyticsService, ...)
-- client variables   (LocalPlayer, ClientData, <Sys>Ui)

local <Sys>Ui = { pendingCalls = {} }
setmetatable(<Sys>Ui, Types.mt)

local System = {
  localOnlyMethods = {},
  players = {},
  tasks = {},
  IsLoaded = false,
}
System.__index = System

if IsServer then
  System.Client = setmetatable({}, System)
  -- System.AllClients = setmetatable({}, System)  -- 需要广播时打开
  PlayerServerClass = require(ServerStorage.classes.PlayerServerClass)
else
  System.Server = setmetatable({}, System)
  LocalPlayer = Players.LocalPlayer
  ClientData = require(Replicated.Systems.ClientData)
end

function GetSystemMgr()  -- 懒加载规避循环依赖
  if not SystemMgr then
    SystemMgr = require(Replicated.Systems.SystemMgr)
    SENDER = SystemMgr.SENDER
  end
  return SystemMgr
end

function System:Init() GetSystemMgr() end -- 只做系统级静态初始化
function System:PlayerAdded(sender, player, args) ... end -- 客户端此时 ClientData 已 ready；在此连接 CharacterAdded 再加载 UI
function System:PlayerRemoving(sender, player) ... end      -- 可选
function System:<业务方法>(sender, player, args) ... end    -- 保持 if IsServer else 双分支

---- [[ Both Sides ]] ----
---- [[ Server Only ]] ----
---- [[ Client Only ]] ----

return System
```

### 4.3 客户端 UI 的 pendingCalls 机制
`Types.mt` 把缺失字符串 key 的调用缓存到 `pendingCalls`。使用该机制的系统在
**首次 Character** 出现后重放（`PlayerAdded` 里连接 `CharacterAdded`，若已有
`player.Character` 则立即跑一次；加载完成后断开连接，后续重生不再 `require` / `Init`）：
```lua
local uiLoaded = false
local uiLoading = false
local characterAdded
local function initUi()
  if uiLoaded or uiLoading then
    return
  end
  uiLoading = true
  local pendingCalls = <Sys>Ui.pendingCalls
  local ok, err = pcall(function()
    local loadedUi = require(script.ui)
    loadedUi.Init()
    local callIndex = 1
    while callIndex <= #pendingCalls do
      local call = pendingCalls[callIndex]
      loadedUi[call.functionName](table.unpack(call.args))
      callIndex += 1
    end
    <Sys>Ui = loadedUi
  end)
  uiLoading = false
  if not ok then
    warn(`[<Sys>] Client UI failed to load: {tostring(err)}`)
    return
  end
  uiLoaded = true
  if characterAdded then
    characterAdded:Disconnect()
    characterAdded = nil
  end
end

characterAdded = player.CharacterAdded:Connect(initUi)
if player.Character then
  initUi()
end
```
这是跨系统早期调用不丢事件的标准写法。加载位置与禁止项见 rule 43，实现边界如下：

- proxy 必须在 system module 顶层创建并设置 `Types.mt`，早于 remote
  presentation 可能到达的时间；UI 尚未加载时，presentation 仍只调用 proxy。
- `Init` 不得读取 profile-backed `ClientData`。`uiLoaded` 只在 require / Init /
  重放全部成功后置位，加载期用 `uiLoading` 防重入；失败时 `warn` 并保持
  `CharacterAdded`，不要把失败锁成该会话内不可重试。这段 `pcall` 只包 UI 启动，
  属于可恢复的表现层失败边界。
- 先保存原 proxy 的 `pendingCalls`，再 require 并完整 Init 真正 UI；保持 proxy
  直到动态队列彻底排空，最后才替换为真实 UI。这样 UI Init 或队列中某个展示方法
  即使 yield，期间到达的展示调用仍会追加到队尾并按到达顺序处理。`SystemMgr`
  的单次调度负责防止重复 `PlayerAdded` 造成重复 handler、schedule 或 UI row。
- `pendingCalls` 只缓冲展示调用，不代表 profile readiness；`ClientData` 时序见 §5.3。

### 4.4 Shared communication types
位于 `configs/Types.lua`：
```lua
export type RemoteEnvelope = { sysName: string, funName: string }
export type ClientBridge = { [string]: ServerToClientMethod }
export type ServerBridge = { [string]: ClientToServerMethod }
export type AllClientsBridge = { [string]: ServerToAllClientsMethod }
```

具体 system 表保留自身方法与 proxy 的类型推断。共享别名只用于 SystemMgr 的
envelope、packed payload、方向性 bridge、request/presentation、lifecycle 和
加载状态边界，不为每个 system 建立封闭合同，也不枚举业务 payload schema。

---

## 5. 数据层

### 5.1 持久化
- `ServerStorage/libs/ProfileStore.lua`（第三方）+ `ServerStorage/modules/DataManager.lua`（封装层）。
- `DataManager` 自己监听 `Players.PlayerAdded`：`PlayerDataStore:StartSessionAsync("Player_"..UserId, { Cancel = ... })` → `profile:Reconcile()` → 在 `player` 下建 `profileLoaded` BoolValue。
- `GameConfig.IsDebug`（通常 `= IsStudio and <flag>`）为真时用 `configs/DebugData.lua` 覆盖 profile 数据。
- 离服释放由 `SystemMgr` 编排调用 `DataManager.PlayerRemoving(player)`；
  `DataManager` 不自行 hook `PlayerRemoving`。ProfileStore 的实际保存、
  重试和线上效果必须在项目环境单独验证。

### 5.2 服务端玩家实例：`PlayerServerClass`
- 单例 `playerInsList[UserId]`，`PlayerServerClass.GetIns(player[, createIfNil])` 取或懒建。
- 常用 API：`GetOneData / SetOneData / AddOneData / GetAllData / ResetPlayerData / ResetPlayerOneData / LogOnboarding / IsVip`。
- `OnChatted` 作为开发者聊天指令入口（通常限 `GameConfig.DevIds` 或 `RunService:IsStudio()`）。
- `PlayerServerClass.PlayerRemoving(player)` 由 `SystemMgr` 在 profile 释放前调用，并清除 `playerInsList[UserId]` 及自持连接。

### 5.3 客户端数据镜像：`Systems/ClientData.lua`
- `PlayerSystem.Client:InitializePlayer(player, { data = allData })` 把服务端 profile 全量打给客户端。
- 客户端 `ClientData.InitData(data)` 按到达顺序合并此前排队的 patch（不通知），再设
  readiness；本地生命周期调度见 §3.7。`ClientData.Initialized` 是这一时刻的一次性
  信号，不得用状态观察推断初始化完成或启动玩家生命周期。
- 未初始化时 `GetOneData` / `GetAllData` / `ObserveKeys` 立即报错；确有需要的非 UI
  调用方显式使用有超时的 `ClientData.AwaitInitialized`。
- 所有客户端读/写玩家数据都走 `ClientData`（rule 30）；状态变化用 `ObserveKeys`，
  一次性表现用所属 system 的专属事件或展示方法。
- 表所有权：`GetAllData` 返回镜像的**实表**（非拷贝、未冻结），`GetOneData`
  返回其字段引用；两者只读，直接写入不会触发 `ObserveKeys` 且会与服务端脱节。
- 只有 `ApplyPatch` 允许写入：先写完全部字段，再按顶层 key 以 `~=`（引用/值相等，
  不做深层比较）只通知实际变化字段的观察者；每个观察者每个事务只回调一次，
  回调之间彼此隔离。
- `ObserveKeys` 只能在 readiness 后注册；注册时同步收到一次完整初始字段集合，
  返回的 subscription 通过只读 `Connected` 与幂等 `Disconnect()` 管理。

### 5.4 增/删持久字段的五处联动
规则见 rule 29 / rule 40（先读取并记录 `GameConfig.IsPublished`）。五处联动：

1. `configs/Keys.lua` 的 `Keys.DataKey` 加/删键名（键表被 `table.freeze`，写入报错；读取未登记键返回 `nil`，不会报错——见 §7.1）
2. `configs/DefaultData.lua` 加/删默认值（ProfileStore `:Reconcile()` 会以此补齐老玩家）
3. `configs/DebugData.lua` 按需同步
4. 运行时读写点（系统 `Presets.lua` / `init.lua` / `ui.lua`）
5. 所有展示/任务/奖励引用该字段的位置

### 5.5 表驱动内容（可选框架模式）
如果项目有 `Excels/` + `ReplicatedStorage/ExcelConfig/`：
- 设计师改 `.xlsx` → 跑 `Excels/ExcelToLua3.py` 生成 `ExcelConfig/<Name>.lua`（会覆盖字面内容，规则见 rule 31）。

---

## 6. 通用工具

常见且跨项目复用的模块（具体项目的存在情况见 `PROJECT_LOGIC.md`）：

| 模块 | 用途 |
|---|---|
| `modules/ScheduleModule` | 统一的周期任务（单个 Heartbeat 跑多个 schedule），`AddSchedule(interval, fn)` / `CancelSchedule(id)` |
| `modules/TableModule` | `DeepCopy` 等表工具 |
| `modules/Util` | 杂项（`Round`、`awardBadge`、`randomByProbability` 等）与框架身份工具 `IsPlayerActive`、`ResolveRequestingPlayer`（§3.3） |
| `modules/TweenModule` | 自定义 Easing + Tween 包装 |
| `modules/Zone` | Zone+ 区域检测 |
| `modules/Bezier` / `modules/Preojectile` / `modules/SpaceModule` | 轨迹、弹道、空间工具 |
| `modules/GAModule` | Game Analytics 接入 |
| `StarterGui/Main/uiController.lua` | **UI 交互统一入口**（按钮 Hover/Click/Ripple、通知、遮罩、blur、modal） |

使用规则见 rule 24 / 25。

---

## 7. 命名与常量约定

### 7.1 `configs/Keys.lua`
- 所有子表与 `Keys` 本身都 `table.freeze`：运行时**写入抛错**，读取未登记 key
  返回 `nil`（不抛错）。因此拼错键名只会在使用处以 `nil` 暴露；把 `Keys.X.Y`
  作为表键或比较值时要在同一处校验非 `nil`。是否升级为 `errorOnNil` 读取报错
  属于项目决策，需记入 `DECISIONS.md`。
- 常见子表：`DataKey / ItemType / QuestType / Rarity / CollisionGroup / Tags / BattleSates / PetStates / WeaponTypes / ...`。
- 新增值时同表追加并保持命名风格。

### 7.2 `configs/GameConfig.lua`
- 版本、`IsDebug`、`GroupId / UniverseId / DevIds`、时间常量（`HalfMinute / OneMinute / OneHour / OneDay / OneWeek`）、`Badges` 映射等。
- Debug 分支通常会把时间常量调短方便测试（本框架常见做法）。

---

## 8. 编码习惯（LLM 在本仓库写代码前，**必读本节**）

这是 Luau 编码规则的**唯一权威清单**；压缩子集与修订顺序见 `AGENTS.md`「Rule Ownership」。

### 8.1 字符串与控制流
1. **反引号插值**：`` `Hello {player.Name} dealt {damage}` ``。不要用 `string.format` 做普通插值。
2. **不写 `do ... end` 块**。用函数、`if`、`for`、`while` 等控制结构来表达作用域。
3. **直白控制流 > 巧妙技巧**。别为省两行代码上复杂的三目/巧表达式。

### 8.2 防御性编程
4. **项目自持的确定性路径不加 nil 保护**。确定性的 module/resource/UI 路径（`script.Presets`、`Replicated.configs.X`、`PlayerGui.Main.<known>` 之类）直接用，让缺失路径在开发期暴露；这不授权用 `assert` 把可编辑 Preset 内容诊断变成生产启动门禁，内容诊断遵守规则 41。
5. **防御性检查只用于真正可选的 runtime state**：玩家驱动的缺席、跨系统时序问题、网络竞态。对官方 API 不默认包 `pcall`：如果输入类型和对象契约已由代码保证，且官方文档没有说明该调用会因运行时条件失败，就直接调用；只有存在真实可恢复失败边界时才加 `pcall`/fallback，避免无效异常包装和额外性能开销。
6. **基于玩家事件的操作前统一确认玩家仍然 active**：共享 predicate 应同时检查 `Players` 归属和框架 removal/cancellation 状态；需要 player instance 时还要处理 `PlayerServerClass.GetIns` 返回 nil。SystemMgr remote 入口、合法 Client→Server handler 和系统内部异步逻辑都必须遵守各自边界。

### 8.3 文件形状（详 §4.2）
7. **系统 `init.lua` 顶部分段顺序固定**：services → requires → common vars → server vars → client vars → system table → `if IsServer then ... else ... end` → `GetSystemMgr` → `Init` → `PlayerAdded` → `PlayerRemoving` → 其他业务方法 → `---- [[ Both Sides ]] ---- / Server Only / Client Only` → 末尾 helper → `return`。
8. **业务方法保留 `if IsServer then ... else ... end` 双分支**（非 `localOnlyMethods` 的方法），即使一边是空占位。扫读时要一眼看出两端各干什么。
9. **helper 位置服从词法可见性**。普通 local function 放在首次使用之前；已声明 module table 上的方法可以在调用代码之后定义。helper 多时按 `common / server-only / client-only` 分组（可用注释段标题）。禁止为了文件顺序创建全局函数。
10. **不预声明 `local f` 再赋值**。只有确有循环引用时才允许有意图的 forward declaration。

### 8.4 抽象与复用
11. **只在满足以下之一才抽 helper**：被复用、非平凡、或显著提升可读性。一次性短逻辑内联就好。
12. **不要包小 wrapper**，比如一个只 `return x.y.z` 的 helper。
13. **explicit names over clever shortening**：`playerIns` 好过 `p`；`totalOreScore` 好过 `s`。
14. **相关逻辑物理相邻**，除非复用需要抽走。
15. **匹配已有风格**：改旧文件时不强推新风格；新文件套本节规则。

### 8.5 架构
16. **不发明 `IsServer / SENDER / SystemMgr / GetSystemMgr / self.Client / AllClients / Server / localOnlyMethods` 的替代品**。
17. **实现顺序：服务端逻辑先，客户端逻辑后**。跨端功能先让服务端权威流程跑通再接 UI。
18. **避免系统间循环 require**。`SystemMgr` 用 `GetSystemMgr()` 懒加载模式规避；新系统如需引用他系统，沿用此模式。
19. **不存大量长期 state 不给清理路径**。每个系统自持缓存必须有 `PlayerRemoving` 或显式 TTL。
20. **广播用 `self.AllClients`，不要用 `self.Client` 循环广播所有玩家**。
21. **非关键高频广播加 `args.unreliable = true`**（走 `UnreliableRemoteEvent`）。
22. **不要 hook `Players.PlayerRemoving` 释放 profile 或清 `playerInsList`**——`SystemMgr` 编排。
23. **跨端方法名按两端语义命名**：如果服务端和客户端两侧都在执行同一个业务动作（如 `EndRun`：服务端结算并通知，客户端清本地表现），优先用命令式方法名并让服务端分支做 `SENDER` 防护；只有纯粹告知“某事已经发生”的客户端事件才用过去式事件名（如 `RunEnded`）。

### 8.6 通用工具
24. **按钮交互用 `uiController.SetButtonHoverAndClick`**，不要手连 `MouseEnter / MouseButton1Click`。
25. **周期任务用 `ScheduleModule.AddSchedule`**，不要写 `while true do task.wait(...) end`。长任务记下 `scheduleId` 以便取消。
26. **Studio/MCP 制作 UI 时默认使用 scale 布局**：屏幕级面板、HUD、按钮栏、卡片、按钮、列表行、图标和文本区域的 `Size` / `Position` 使用 scale，offset 保持 `0`。只有确实需要固定像素尺寸时才使用 offset，并在任务说明或属性命名中明确原因；不要留下以 1920x1080 像素为基准的固定 `RightBar` / HUD 面板 / 弹窗布局。
    - **文字随容器缩放**：不要为 `TextLabel` 创建 `UITextSizeConstraint`，包括 Studio 模板和运行时创建的标签。需要响应式字号时，使用按比例布局的文本区域和 `TextScaled = true`，并在目标视口尺寸下验证文字可读、完整显示。Studio 中已观察到：在 `TextScaled = true` 之后写 `TextWrapped = false` 会关闭 `TextScaled`，文字退回默认字号；需要缩放的文本保持 `TextWrapped = true`，生成后检查实例树中的 `TextScaled`。
    - **方形元素锁定比例**：方形图标、按钮、徽标、关闭键和头像框使用 `SizeConstraint = RelativeYY` 或 `RelativeXX` 配合 `Size = UDim2.fromScale(s, s)`，或添加 `UIAspectRatioConstraint`；图片本身为方形时，不依赖 `ScaleType.Fit` 掩盖非方形容器。背景、横幅及非方形资源按各自用途布局，不批量套用方形约束。
    - **居中用锚点表达**：需要在父级居中的轴，`AnchorPoint` 和 `Position` 的对应分量都设为 `0.5`；只居中一个轴时保留另一轴的对齐意图。Layout 管理条目间排布，锚点管理条目内部的对齐，不用手算左上角补偿来模拟居中。
    - **描边随界面缩放**：默认用 `UIStroke.StrokeSizingMode = ScaledSize` 和比例 `Thickness`；从 `FixedSize` 转换时按父元素的实际短边换算，不能只切枚举而保留像素数值。转换后检查不同屏幕上的视觉粗细。
27. **复杂/可调实例归 Studio，不归 Rojo JSON**：可人工调整的 UI prefab、复杂 Model、VFX/SFX、rig 等深层实例树不要用 `.model.json` / `.meta.json` 或源码占位来创建和维护；直接在 Studio/MCP 中创建，Luau 只负责 `WaitForChild` 绑定、状态切换和动态数据更新。
    - **运行时例外**：Topbar/图标包、从 Studio 模板克隆的实例、短时 VFX/SFX 播放实例，以及不供人工调整的非 UI 运行时对象，可以在运行时创建。
    - **信任 Studio 声明**：源码或文档引用的 `Workspace` / `StarterGui` / `ReplicatedStorage` 路径默认已存在于当前 Studio Place；运行时缺节点先按 Place、同步或命名问题排查，不在源码里补占位资产树，除非用户明确要求最小占位。
28. **不固定数量 UI 用 ScrollingFrame + Template**：Frame 中的单元格数量不固定、可能超出可视区域时，容器应使用 `ScrollingFrame`，并在容器下制作 `Template` / `ItemTemplate`；Template 由初始化代码显式 `Visible = false` 隐藏，运行时代码只负责 `Clone`、绑定数据、设置可见性 / `LayoutOrder`、清理旧克隆，不要重复 `Instance.new` 搭建每个条目的样式结构。
    - **重复条目与连续区块由 Layout 排布**：同类条目用容器配 `UIListLayout` / `UIGridLayout` 和 `LayoutOrder`；连续的标题、内容区块也由父级 Layout 排序，避免逐项维护 Position。
    - Template 在制作预览时即隐藏，初始化仍显式隐藏；数量可变的内容配自动高度 / `AutomaticCanvasSize`，验证增删条目、改变区块尺寸后能重排并滚动到最后一项，不能只检查初始数量。

### 8.7 数据层
29. **持久字段新增/删除**：决定 `schemaVersion`、迁移和兼容策略前，必须先读取目标项目 `GameConfig.lua` 的实际 `GameConfig.IsPublished` 并按 rule 40 记录决策；随后将 `Keys.DataKey` + `DefaultData` + `DebugData` + 运行时读写点 + 下游消费者在**同一次改动里**全部落地。
30. **客户端别自建 profile 字段缓存**，走 `ClientData`。
31. **不直接编辑 `ExcelConfig/*.lua` 字面量**——改 xlsx 再导出。聚合/派生放 `Presets.lua`。

### 8.8 测试与收尾
32. **离开前清临时 debug `print`**，保留必要 `warn`。服务端长期的玩家会话、
    Profile 状态和玩家实例创建诊断日志可恒定保留；不要仅因它们使用 `print` 就删除。
33. **关键路径只在存在真实失败边界时用 `pcall`/`xpcall`**；`SystemMgr` 已在非 Studio 环境下为 remote 套 pcall，业务内部不必再套一层。确定性官方 API 调用（例如已确认是 `Model` 且满足契约的 `Model:ScaleTo`）直接调用；不要为形式上的 fallback 或不可能的类型错误增加异常包装。
34. **验证分层与 owner 预算**：属于流程规则，唯一权威是 `AGENTS.md`「Validation Tiers」。
35. **Studio 调试数据与 owner 账号存档**：`IsDebug` / `DebugData` / 存档读写权限及持久化、
    重进验证方式见 `AGENTS.md`「Validation Tiers」第 2 层。
36. **agent 控制的 Studio/MCP 轮次**：不受 owner 轮次限制，见 `AGENTS.md`「Validation Tiers」。

### 8.9 玩家触碰边界
37. **玩家触碰由客户端检测、服务端裁决**：玩家角色接触 Pad、按钮、区域入口等
    gameplay 交互时，`BasePart.Touched` / `TouchEnded` 只在客户端连接，客户端立即
    执行获授权的本地表现并向显式 `ClientToServer` 方法提交最小意图；服务端不得把
    `Touched` 作为玩家交互入口，必须重新验证真实玩家、参数、当前状态、目标、距离/
    位置、频控、权限和幂等性，且只有服务端可以修改奖励、货币、持久数据或其他权威
    状态。纯客户端物理/VFX 接触不需要 remote；非玩家接触和通用底层库不应被误改成
    客户端可决定权威结果。

### 8.10 配置所有权与诊断
38. **Presets 的图片配置统一引用 `configs/Textures.lua`**：系统 Presets 不直接保存图片 asset 字面量；动画、音频和 Roblox 内置 `rbxasset://textures` 不属于这条图片配置规则。
39. **Developer Product / Game Pass 数字 ID 只定义在 `EcoSystem/Presets.lua`**：其他系统和 Presets 只保存稳定的 `productKey` / `gamePassKey` 以及功能元数据，再通过 EcoPresets 解析数字 ID；不得复制 ID 做一致性比较。
40. **`GameConfig.IsPublished` 是 owner 维护的发布生命周期标记**：`false` 表示尚无需要兼容的生产玩家数据，可在任务明确记录后省略旧数据迁移；`true` 后，持久字段、经济 ID 和配置结构变更必须设计兼容/迁移。agent 不得根据 Studio/Place 状态推断、修改或重置该值。
41. **Preset `Validate` 与 transition matrix 分工明确**：`Validate` 只检查类型、范围、唯一性和真实可达的跨表引用，失败时输出带配置键的 `warn` 并跳过坏条目，不得阻断其他系统/条目启动；可编辑的图片、策划数值、目录数量和顺序不得锁成固定字面量。`RunTransitionMatrix` 是显式验证时运行的纯内存回归测试，不得从生产 `Init` 自动运行或 `assert`。

### 8.11 范围与复杂度
42. **Roblox 游戏保持任务范围和复杂度成比例**：以当前任务冻结的验收标准、产品边界和现有框架为最小实现范围；不要因未来假设新增通用框架、抽象层、迁移系统、全局 ledger、过度完整的 schema 或额外恢复路径。只有真实的作弊、持久化、奖励、生命周期或运行时失败边界才增加复杂度；其余想法记录在 `Out Of Scope` 或 `Decision`，留待明确任务。

### 8.12 系统模板
43. **新建系统必须复制 `Systems/Template/`**：改名后把 `TemplatePresets` 改为 `XXPresets`、`TemplateUi` 改为 `XXUi`。客户端 UI 只能在 `PlayerAdded` 里对 `CharacterAdded`（以及已有 `player.Character`）做一次 `require(script.ui)` / `Init` / `pendingCalls` 重放，完成后断开 `CharacterAdded`；禁止在系统 `Init` 或 presentation 里加载 UI，也不要抽出可被那些路径调用的 `loadXxxUi`。详 §4.3 / §9.1。

### 8.13 Lune 回归（可选）
44. **Lune 只做确定性逻辑回归**：项目安装 Lune 后，测试放 `tools/luneTests/`，从仓库根运行 `lune run tools/luneTests/run.luau`。spec 通过 `@lune/fs` / `@lune/luau` 加载真实 `src` 源码并 mock 外部依赖，覆盖纯计算、经济、状态机、配置校验；不测 Instances、UI、Streaming、网络或 Profile，也不替代 Studio/TestSystem。Lune 不可用不阻塞任务，按 `Not Verified` 或 owner-run 记录。模板见 `templates/luneTests/`；该目录一次性复制、不纳入 `rules-sync.json`，复制后由项目自己维护。

---

## 9. 开发工作流（与框架相关的部分）

### 9.1 新增系统
1. 按 rule 43 复制 `Systems/Template/` 并改名
2. 按需增删 `Presets.lua / ui.lua / Modules/`
3. 在 `SystemMgr.lua` 的 `systems` 里 `require` 它
4. 只有需要优先初始化才加进 `LoadOrder`
5. 仅服务端/框架内部触发的方法用 `SENDER` 并在服务端分支校验；合法
   Client→Server 请求用 `Util.ResolveRequestingPlayer(sender, player)` 得到
   请求者（§3.3），再验证参数、状态、所有权、频控和权限；`Template/init.lua`
   的 `RequestExample` 是最小形状。内部工具放 `localOnlyMethods`，不得暴露为
   请求入口。客户端 UI 按 §4.3 / rule 43 加载。

### 9.2 新增持久字段
→ §5.4 五处联动。

### 9.3 跨系统调用
```lua
local SystemMgr = require(Replicated.Systems.SystemMgr)
SystemMgr.systems.BackpackSystem:DeleteItems(SENDER, player, { items = ... })
```

### 9.4 测试
- 验证分层、owner-run 预算、`Owner-Deferred` 和性能门禁见 `AGENTS.md`
  「Validation Tiers」「Risk And Acceptance」；探针审批见 `docs/workflows/VERIFY.md`。
  本节只记录框架相关的测试机制。
- AI 需要直接检查真实运行时状态或调用已注册系统的普通方法时，可以提供
  Studio-only runtime test bridge：由真实服务端/客户端启动脚本在 `SystemMgr.Start()`
  成功后安装本地入口，跨端调用使用 Studio-only transport。桥必须查真实
  `SystemMgr` 注册表和 ready 状态，禁止通过 Command Bar 重新 `require` 的隔离副本
  作为运行时权威；必须拒绝生命周期方法，并在非 Studio 环境不创建实例、不注册
  transport、不处理请求。跨端请求应保留明确的目标上下文、玩家身份、超时和结构化
  结果；测试桥不得替代生产 remote 契约或放宽业务方法自身的权限/状态校验。
  桥可提供少量 Studio-only helper，在 live VM 内调用模块函数、执行已绑定按钮回调、
  读写当前 Studio owner 测试玩家的 profile key（写入同步客户端数据镜像）；helper
  是通用测试能力，不得承载任务专用逻辑，项目的 MCP 测试方法记录在项目文档。
  测试桥（如 `StudioTestBridge`）直接调用系统方法并可注入 `SENDER`，因此它
  **绕过**生产 RemoteEvent 的封包、方向 allowlist、readiness 与身份解析；经桥
  通过的用例不证明 dispatcher 行为，涉及拒绝矩阵或请求者解析的验证必须走
  真实 `RemoteEvent:FireServer`。
- 静态一致性检查从项目根运行项目内快照副本
  `python tools/framework/framework_tool.py framework-check`；规则同步比对与复制分别用其
  `check` / `sync` 子命令（该工具本身也是受管快照文件）。
- 获批的 Studio-only `TestSystem` 等探针须保证非 Studio 不注册、不运行，自持方法和
  计数，不 patch 生产方法；数据范围与输出元数据见 `docs/workflows/VERIFY.md`「Probes」。

---

## 10. 与其他文档的分工

- **本文件（`FRAMEWORK.md`）**：跨项目复用的框架机制与约定，不写任务进度、TODO 或决策。编码规则以 §8 为唯一权威。
- **`BOOTSTRAP.md`**：启动路由+慢变事实（项目定位、入口、doc map）。**不写实现进度/功能状态快照**。
- **`PROJECT_LOGIC.md`**：仅本项目的事实（业务玩法主线、已知遗留、速查）。活跃系统集合只看 `SystemMgr.lua` 注册表，不在任何文档里复制。换项目就重写。每条 bullet 控制在两行内，只写"有什么/谁权威/边界在哪"，不堆实现叙事——实现细节以源码为准。
- **`TASK_STATE.md`**：Active / Ready / Blocked / Review / Commit Pending / Backlog 的短索引；详细合同、证据和 accepted 历史放 task 文件或 archive。
- **`AGENTS.md`**：默认读取规则、权威层级、流程规则和 workflow router；编码要求按需路由到 §8，不在入口重复整份清单。
- **`.cursor/rules/*.mdc`**：Cursor 专属注入的压缩子集，规则见 AGENTS「Rule Ownership」。
