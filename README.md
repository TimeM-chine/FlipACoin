# Flip A Coin

单桌 8 人、弱社交、高频翻币的 Roblox 桌面运气与成长游戏（基于 Rojo 与 SystemMgr 5.4 框架构建）。

## 核心定位与玩法设计

- **单桌 8 人同桌体验**：每服一张主桌（`CoinFlipTable`，8 个座位 `Seat01`–`Seat08`），玩家进服自动入座并按同桌人数动态均分 360° 排位；低人数服务器由服务端 `FakePlayerSystem` 补位，真实玩家需要座位时即时让座。
- **高频翻币与连胜成长**：玩家点击主 `FLIP` 按钮（或 `Space` / `ButtonR2` / `Auto Flip`）触发服务端权威翻币；Heads 产出主要 Cash（数据键 `wins`）并累积 Round Streak，Tails 发放少量保底 Cash 并打断连胜（含首局隐形保护、Bad Luck Pity、Edge Stand、Lucky Coin 重掷与 Perfect Five 全桌共享 Table Bonus）。
- **局内四项升级与重生多币**：用 Cash 升级 `Value / Combo / Speed / Luck`；达到门槛后执行 Rebirth 获取 Rebirth Points（数据键 `fateShards`），解锁 `Coin Spread`（1–5 枚多币扇形翻抛）与 `Chain Start / Quick Start / Lucky Start` 永久开局基线。
- **外观装配与轻量长线**：Coin / Desk Setup / Chair 商店购买与背包换装、座位桌搭与椅子实时可视化、每日三项轻量目标、Profile XP 等级成长与排行榜。
- **全端支持**：键鼠、触屏（手机/平板横屏安全区）与完整手柄导航。

## 产品 Non-Goals

- 不走开放大厅 Simulator、宠物孵化、强社交交易或复杂任务线。
- 不在未授权前提下修改核心经济公式、概率参数、价格、商品 ID 或重生节奏。
- 不自动发布游戏、修改线上商品或操作生产数据。

## 快速开始

```bash
rojo serve
```

在 Roblox Studio 中打开 Flip A Coin 对应的 Place 并连接 Rojo（默认端口 `33002`）。

## 文档导航

- [AGENTS.md](AGENTS.md)：跨工具工作契约与流程路由。
- [docs/BOOTSTRAP.md](docs/BOOTSTRAP.md)：启动路由、运行权威与工具路径。
- [docs/FRAMEWORK.md](docs/FRAMEWORK.md)：通用 SystemMgr 5.4 框架与 §8 编码规范（唯一权威）。
- [docs/PROJECT_LOGIC.md](docs/PROJECT_LOGIC.md)：Flip A Coin 已核实的源码运行地图。
- [docs/UI_ARCHITECTURE.md](docs/UI_ARCHITECTURE.md)：Studio / Rojo UI 所有权与 `uiController` 契约。
- [docs/DECISIONS.md](docs/DECISIONS.md)：长期项目决策。
- [docs/TASK_STATE.md](docs/TASK_STATE.md)：任务状态索引。
- [docs/tasks/](docs/tasks/)：任务契约（字段权威见 `TASK_TEMPLATE.md`）。
- [docs/MCP_TESTING.md](docs/MCP_TESTING.md)：Studio MCP 运行时验证指南。
- [docs/ANALYTICS_GUIDE.md](docs/ANALYTICS_GUIDE.md)：Flip A Coin 埋点字典与分析查询指南。
- [docs/archive/](docs/archive/)：历史任务日志与归档资料。
