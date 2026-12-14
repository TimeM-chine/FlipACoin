# BOOTSTRAP

Flip A Coin 是单桌 8 人、弱社交、高频翻币的 Roblox 桌面运气游戏。产品意图归 `README.md`，源码及 Studio 事实归 `PROJECT_LOGIC.md`。

## 运行权威

- 服务端入口：`src/ServerScriptService/server.server.lua`。
- 客户端入口：`src/StarterPlayer/StarterPlayerScripts/client.client.lua`。
- 系统注册与生命周期：`src/ReplicatedStorage/Systems/SystemMgr.lua`。
- 持久化入口：`src/ServerStorage/modules/DataManager.lua`（基于 `ServerStorage/libs/ProfileStore.lua`）。
- 默认 schema：`src/ReplicatedStorage/configs/DefaultData.lua`。
- 发布元数据与核心玩法参数：`src/ReplicatedStorage/configs/GameConfig.lua`（`IsPublished = false`）。

目录存在不代表系统启用；活动集合只读 `SystemMgr.lua` 注册表，文档不复制清单。

## 文档路径

- `README.md`：产品定位、核心玩法与 Non-Goals。
- `docs/PROJECT_LOGIC.md`：已核实的代码事实与未验证边界。
- `docs/UI_ARCHITECTURE.md`：UI 的 Studio / Rojo 所有权和绑定约定。
- `docs/DECISIONS.md`：长期项目决策。
- `docs/TASK_STATE.md`：任务索引。收到「实现 Goal1」「实现 Goal2」「实现 Goal3」时，按 [The Luck Update · GOAL 入口](TASK_STATE.md#the-luck-update--goal-入口) 定位指定契约。
- `docs/tasks/`：任务契约；`TASK_TEMPLATE.md` 是字段权威。
- `docs/workflows/`：按 `AGENTS.md` 路由只读取一个工作流。
- `docs/FRAMEWORK.md`：通用框架（v5.4）和 §8 Luau 编码规则。
- `docs/MCP_TESTING.md`：AI 通过 Studio MCP 做运行时验证的方法、`StudioTestBridge` helper 与清理清单；仅运行时验证时读取。
- `docs/ANALYTICS_GUIDE.md`：Flip A Coin 埋点事件字典与 Open Cloud 查询用法。
- `docs/archive/`：历史任务与旧规划归档。

## 工具路径

- `tools/framework/framework_tool.py`：规则同步比对与框架静态检查（`check` / `sync` / `framework-check` / `find_tool`）。
- `tools/products/create_product.py` 与 `tools/products/README.md`：可复用商品 API helper，必须显式指定 `--universe-id` 并遵守 `AGENTS.md` 目标选择规则。
- `tools/analytics/query_metrics.py` 与 `tools/analytics/OPEN_CLOUD_ANALYTICS.md`：可复用 Open Cloud 分析查询工具，目标 Universe、日期和漏斗均通过参数显式传入，`--dry-run` 可离线预览请求。
- `tools/luneTests/`：离线确定性 Luau 逻辑回归 harness 与 Flip A Coin 玩法计算用例。
- `tools/tests/test_portable_tools.py`：分析/商品工具离线 mock 回归测试。
- `tools/upload_flipacoin_textures.mjs`：Flip A Coin 贴图上传辅助脚本。

## 规则来源

项目拥有 CentralRules 的本地快照，不例行拉取。规则基线的唯一权威为根目录
`.rules-sync.json` 的 `centralBaseline`；先用
`python3 tools/framework/framework_tool.py check` 核对漂移。源码中的框架版本与规则集版本独立。

## 验证工具

macOS（2026-12-14）：
- StyLua：`/Users/magicalhailuo/Library/Application Support/Cursor/User/globalStorage/johnnymorganz.stylua/stylua`
- Selene：`/Users/magicalhailuo/Library/Application Support/Cursor/User/globalStorage/kampfkarren.selene-vscode/selene`
- Rojo：`~/.aftman/bin/rojo`（7.7.0）
- Lune：当前本机未安装；涉及 Lune spec 回归时按 `Not Verified` 或 owner-run 记录。
- 框架静态检查：`python3 tools/framework/framework_tool.py framework-check`
- 离线便携工具测试：`python3 -m unittest tools/tests/test_portable_tools.py`

Windows PowerShell：
- StyLua：`%APPDATA%\Cursor\User\globalStorage\johnnymorganz.stylua\stylua.exe`
- Selene：`%APPDATA%\Cursor\User\globalStorage\kevingamer3d2.selene-vscode\selene.exe`
- Rojo / Lune：由本机 Aftman shim 提供。

StyLua 版本差异按 advisory 记录；Selene 使用 `--allow-warnings`。
仅映射、实例树或资源结构改动需要 `rojo build`，纯 Luau 改动不要求。
修改或 Play 前按相关工作流用 `list_roblox_studios` 核对当前打开的 Studio Place 确实为 Flip A Coin。
