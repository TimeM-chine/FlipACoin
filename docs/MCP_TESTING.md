# MCP Testing

AI 运行时验证完全通过 Roblox Studio MCP 完成，不请 owner 代为点击。验证层级、
预算和账号数据权限归 `AGENTS.md`「Validation Tiers」；本文件只记录 Flip A Coin
的 MCP 测试方法。操作前必须先用 `list_roblox_studios` 确认目标 Place 确实是
Flip A Coin，禁止修改其他打开的 Studio 实例。

## 运行时权威

- `execute_luau` 的 `Server` / `Client` 可读写同一 DataModel 的实例（`PlayerGui`、
  `Workspace`、属性），但 `require` 得到的是隔离副本，模块缓存和系统状态不可信。
- 需要 live VM 的逻辑一律走 `StudioTestBridge`（仅 Studio，见下）。
- 运行前确认 Rojo 已同步：MCP 读 Edit 的 `Source` 是否含刚改的代码。

## StudioTestBridge

入口：服务端 `ServerStorage.StudioTestBridge`，客户端
`Players.LocalPlayer.PlayerScripts.StudioTestBridge`（`BindableFunction`）。
`:Invoke(request)` 返回 `{ ok, values = { n = ... }, error, traceback, context }`。
`target` 可跨端（`"server"` / `"client"`），实例参数按引用传递。

| 请求 | 用途 |
|---|---|
| `{ target, system, method, args, injectSender? }` | 调用已注册系统的普通方法；`injectSender = true` 注入 `SENDER` |
| `{ target, helper = "callModule", args = { ModuleScript, "Fn" 或 ":Method", ... } }` | live VM 的模块函数，例如客户端 `ClientData:GetOneData`、`CoinFlipSystem.ui` |
| `{ target = "client", helper = "click", args = { GuiButton } }` | 执行 `uiController` 为该按钮绑定的回调（逻辑，不是物理输入） |
| `{ target = "server", helper = "getData" / "setData", player, args = { player, key, value? } }` | 读写 owner 测试玩家的 profile key；请求必须带 `player` 且等于 `args[1]`；`setData` 不接受 `nil`，并同步推送至 `ClientData` |

`args` 带 `n` 以保留 `nil`。测试桥绕过生产 `RemoteEvent` 的封包和身份解析（FRAMEWORK §9.4），
验证 dispatcher 或拒绝矩阵必须运行 `ServerStorage.SystemMgrRegression:Invoke()` 或走真实 `FireServer`。

## 框架回归与 Flip A Coin Studio QA 情景

- **框架核心回归（Studio Play Server）**：`game.ServerStorage.SystemMgrRegression:Invoke()`，
  覆盖启动幂等、`ResolveRequestingPlayer`、真实客户端到服务端 `RemoteEvent` 拒绝矩阵（含伪造第二槽位）、隔离 `ClientData` 行为。
- **业务 QA 情景（`TestSystem`，仅 Studio 注册）**：
  - 保留原有全部情景：`freshRun`、`upgradeReady`、`rebirthReady`、`coinSpread`、`multiCoin2`–`multiCoin5`、`perfectFive`、`edgeStand`、`longSession`、`notificationPriority`。
  - 可通过 StudioQA 面板按钮或 `StudioTestBridge` 触发，验证自动入座、四项升级、Rebirth、多币扇形、Perfect Five / Table Bonus、Edge Stand、长测与通知抢占。
- **日志检查**：`get_console_output`。

## 清理清单

所有临时实例、绑定名以 `TASK-xxx_` 或 `TASK0xx_` 开头，便于扫描。交接前逐项确认：

1. 恢复快照的全部 profile key，`getData` 复核。
2. 销毁临时实例，解绑临时 RenderStep，恢复 Camera。
3. 改过的源码（`GameConfig.IsDebug`、`DebugData` 等）逐字恢复，MCP 复核 Source。
4. Stop 回 Edit，扫描 `TASK` 前缀残留。

注意：Studio 开启 API 访问时 `ProfileStore` 写入真实 DataStore，只允许操作 owner 自己的测试账号数据，不得操作其他玩家数据。
