# 商品工具

保留可跨项目复用的 Open Cloud 操作。所有入口都要求显式正数 `--universe-id`。目标选择遵循 [AGENTS](../../AGENTS.md#roblox-studio-tooling)。

认证使用 `ROBLOX_API_KEY` 或已忽略的 `tools/keys/roblox_api_key.txt`。目录、商品 ID 和操作结果由 Flip A Coin 项目自行维护。

| 工具 | 输入/范围 | 写入字段 |
| --- | --- | --- |
| `create_product.py` | catalog 中的条目，可用 `--only-key` 缩小范围；创建前完整校验所选条目 | 仅按明确的 DeveloperProduct / GamePass 类型创建 |
| `update_prices.py` | `allocated=true` 的条目，按 `kind + newId` 匹配目标 Universe 的列表，可用 `--only-key` | 只 PATCH `price`，不改在售状态 |
| `update_products.py` | `allocated=true` 的条目，按数字 ID 匹配，可用 `--only-key` 与可选 `--icon-dir` | PATCH `name`、`description`、`price`、`isForSale=true`；指定 `--icon-dir` 时按 `<key>.png/.jpg/.bmp` 附带图标上传 |
| `rename_unused_products.py` | `allocated=false` 且 `kind=DeveloperProduct` 的条目，可用 `--only-key` | 只 PATCH `name`；按所选顺序生成 `<name-prefix> NN` |

三项更新工具比较线上与目标值，跳过相同项并记录 JSON 结果。改名工具可用 `--name-prefix` 指定前缀。

为 Flip A Coin 操作时，通过 `--catalog` 传入对该 Universe 核实过的目录。创建条目需要唯一非空字符串 `key`、明确的 `kind`（`DeveloperProduct` 或 `GamePass`）、非空 `name` 和非负整数 `price`（不接受 bool 或数字字符串）；所选条目全部通过校验后才读取凭据或发起创建，空选择/缺少指定 key 会失败。更新条目另需要 `newId`、`allocated`，完整元数据同步还需要 `description`。

创建工具的 `--dry-run` 只做离线目录验证并写本地计划，不读取凭据或访问网络。`--list-only` 是独立的只读线上列表模式，不加载 catalog；两种模式同时指定时以 list-only 为准。

```bash
python3 tools/products/update_prices.py --help
python3 tools/products/update_products.py --help
python3 tools/products/rename_unused_products.py --help
```

四项工具的默认结果 JSON 和 `tools/analytics/raw_*.json` 已被 Git 忽略；手工维护的 catalog 不忽略。

离线回归：`python3 -m unittest discover -s tools/tests -p "test_portable_tools.py" -v`。全部远程边界和凭据读取都由测试替身替换，不操作真实资源。
