# Flip A Coin 上线可行性复核

2026-12-14 · 源码基线 `3609ba9` · 产品与平台风险评估

**值得做一次小规模免付费测试。当前版本先保持封测，暂缓原样开售和大额投放。** 抛币本身容易理解，第一次把一枚硬币变成两枚才是最有说服力的成长体验。先验证玩家能否发现这一步、体验后是否愿意再玩一轮。没有证据支持先重做整个项目。

本次核对两端入口、[系统注册表](../src/ReplicatedStorage/Systems/SystemMgr.lua#L57)、实际配置和历史验收记录。Studio 当前打开其他项目，未复跑本作，也未核验后台账号、商品状态或线上数据。下文是发布建议，不能保证审核结果。

## 1. 规则和商业化

[Roblox 的赌博内容定义](https://create.roblox.com/docs/production/promotion/content-ratings)禁止可玩的赌博和模拟赌博，包括下注、押注和赌场式机制。提高年龄分级不能解除禁令。

- 当前 [RequestFlip](../src/ReplicatedStorage/Systems/CoinFlipSystem/init.lua#L670) 校验座位和冷却，免费翻币，玩家无需押正反面。默认单币正面给 10 Cash，反面给 2 Cash，连胜中断也不没收余额。没有发现玩家之间押注或输家向赢家转账。按此实现，定位为增量成长游戏有合理依据。
- 保留免费尝试和双面正收益。发布画面展示真实升级、多币和同桌反馈，避免筹码、下注倍率、赌场场景或赢取 Robux 的暗示。最终判断仍取决于完整体验和素材。

**当前主要风险是购买后改变概率。** [付费随机物品指南](https://create.roblox.com/docs/production/monetization/paid-random-items)区分纯免费随机奖励与付费调整概率的机制。后者应在购买前量化影响，生效时动态展示真实概率。涉及付费随机物品的路径还应按用户检查 `ArePaidRandomItemsRestricted`，按规则提供合适的替代方案或阻止访问。官方没有对本作逐项裁定。

| 源码事实 | 发布影响 |
|---|---|
| [Lucky Charm 和 VIP](../src/ReplicatedStorage/Systems/EcoSystem/Presets.lua#L819) 分别增加 4 和 1 个百分点，实际受上限和保护机制影响。 | 静态商品描述无法完整说明加成生效后的实际概率。 |
| [Apex Bundle](../src/ReplicatedStorage/Systems/EcoSystem/Presets.lua#L417) 写着「3 apex cosmetics」。三件全装备合计加 21.8 个百分点，最高阶币还可能重掷一枚反面。 | 商品描述漏掉重要属性，不能按纯外观处理。 |
| Robux 可买 Cash 或 RP，Cash 能买 Luck 和装备，RP 能买 Lucky Start 和 Coin Spread。 | 对间接路径逐项复核。固定发货本身不能排除后续对随机结果的影响，也不代表所有固定商品都违规。 |
| [HUD](../src/ReplicatedStorage/Systems/CoinFlipSystem/ui.lua#L1319) 读取基础派生值。[实际判定](../src/ReplicatedStorage/Systems/CoinFlipSystem/Presets.lua#L215)另计首局保护、连续失败补偿和装备重掷。源码未找到按用户限制付费随机物品的检查。 | 默认新档显示 30%，首翻实际 37%，首次反面后下一翻 41%。应区分基础值、当前单币概率和整轮成功率。 |

**首测方案**　暂停 Robux 商品销售，核对体验内入口、后台在售状态和已有权益，保留免费成长。若以后恢复售卖，优先选择无数值的外观，复核商品所属体验、实际价格、限制用户路径和重复购买处理，再验证购买、发货及重登。首测暂缓全部付费是降低验证成本的选择，平台没有要求本作全部下架。

## 2. 同类作品能说明什么

| 对照 | 观察 | 对本作的意义 |
|---|---|---|
| [Fauna Studio 的 Coin Flip](https://www.roblox.com/games/99416896791343/Coin-Flip) | 同样有抛币、连胜、自动翻和重生，还宣传 20 阶重生及 80 多件收藏品。[BloxBunny](https://bloxbunny.com/games/10251837812/upd-4-coin-flip) 记录累计约 510 万访问，2026-10-24 至 11-20 日均约 291 次访问。[RoWatcher](https://rowatcher.com/games/10251837812/upd-4-coin-flip) 的累计量级一致。 | 题材有获客先例，累计访问无法说明当下持续需求。内容数量也不足以推断回访率。 |
| [Just Flip Bro](https://www.rolimons.com/game/83574430507127) | 猜正反、追连胜。第三方快照约 321 万访问，历史峰值 466 人同时在线。 | 玩家能理解一句话挑战。本作的主动选择在升级和重生，宣传别让人以为能猜面下注。 |
| [Card Flipping Incremental](https://www.roblox.com/games/73758026937651/Card-Flipping-Incremental) | 强调主动操作逐步转为自动化以及多层重置。 | 同类游戏给玩家持续改变玩法的目标。本作最早能提供的变化是双币。 |

这些是选取的对照样本，存在幸存者偏差。访问量含重复进入，无法据此预测独立用户、留存、利润或本作成功率。建议首图使用真实桌面与多币翻起的瞬间，首句可用 **Flip one coin. Grow to five. Share a Perfect Five with your table.**

## 3. 玩家在前几分钟会经历什么

依据 [新档](../src/ReplicatedStorage/configs/DefaultData.lua)、[翻币配置](../src/ReplicatedStorage/configs/GameConfig.lua#L108)、[结算](../src/ReplicatedStorage/Systems/CoinFlipSystem/Presets.lua#L383) 和 [重生树](../src/ReplicatedStorage/Systems/RebirthSystem/Presets.lua#L1879) 离线模拟 100,000 个新档。采用固定种子 20261214，32 位线性同余序列，乘数 1664525、增量 1013904223。按当前公式逐轮抽样，计入连胜、首局保护、失败补偿、Edge Stand 和三个每日目标。无付费、同桌奖励或外部增益。

| 阶段 | P10 | 中位数 | P90 |
|---|---:|---:|---:|
| 新档 9 Cash，首次攒够 12 买 Value | 1 翻 | 2 翻 | 2 翻 |
| 只买一次 Value，从开局累计到 250 Cash 可首次重生 | 16 翻 | 23 翻 | 37 翻 |
| 重生后从 30 攒到 180 买第一枚商店币，保留单币 | 13 翻 | 19 翻 | 25 翻 |
| 同样条件，先花 1 RP 买 Coin Spread | 6 翻 | 10 翻 | 14 翻 |

后两行从相同首轮状态分支，各自保留每日进度和失败计数，不再买局内升级。以基础间隔 1.6 秒连续翻，首翻至 23 翻仅冷却就需约 35 秒。实际还要加加载、操作、看面板和网络用时。结果只描述一种操作策略，无法推算真实新手完成率。

### 最值得改的三个地方

1. **让第一次重生兑现双币。** [当前提示](../src/ReplicatedStorage/Systems/CoinFlipSystem/ui.lua#L781) 在攒钱时提过 Coin Spread，但[正式步骤](../src/ReplicatedStorage/Systems/CoinFlipSystem/Modules/Onboarding.lua#L294) 在重生后转到买币、装备。建议突出 1 RP 双币选项，允许跳过，先让玩家亲手翻一次双币，再引导逛商店。暂不降低 250 门槛。
2. **解释为什么多一枚币反而容易断连胜。** 固定每枚正面率 30%，忽略保底和重掷，双币至少一正的概率为 51%，三币至少两正只有 21.6%。三币仍可获得更多 Cash。升级预览应分别显示收益和续连条件，再观察三币阶段的退出情况。
3. **让新手也体验到同桌的价值。** [Table Bonus](../src/ReplicatedStorage/Systems/CoinFlipSystem/init.lua#L321) 仅由真人五正触发，给同桌其他真人各 15 Cash。五币共需 1+3+9+27=40 RP，免费路线每次重生最多 8 RP，至少需 5 次。即使已有五币，固定 30% 且无重掷时五正也只有 0.243%。新人可以蹭到老玩家的奖励，全新玩家桌很难早期看到。先观察双人首局，若玩家感受不到彼此，再试一次全桌累计正面的小目标，单人仍可完成。

## 4. 发布顺序与继续投入的条件

1. **封测复核。** [7 月记录](LAUNCH_QA_EVIDENCE.md) 有修复后 30 分钟 818 次结算、2/8 人及真机通过的历史证据。恢复正确的 Studio 场景，确认 8 人上限、生产环境无 QA 入口，复测双客户端五正发奖、重登保留 RP 和装备。整理实机首屏、多币、同桌画面及短视频。参照[原有发布清单](SOFT_LAUNCH_RELEASE_GATE.md)。
2. **首批真实玩家。** 按[发布条件](https://create.roblox.com/docs/production/publishing/publish-games-and-places)核验账号和分级。建议先面向已通过年龄检查的 16+ 玩家小测。若希望覆盖 Kids / Select，按[官方要求](https://create.roblox.com/docs/production/publishing/kids-and-select)核验身份、两步验证、订阅或费用及完整分级。常规评估涉及 60 天内 100 名符合平台活跃和年龄检查条件的独立玩家及安全审核。后台 Manage Audience 显示实际进度，普通访问计数不能替代。16+ 小测结果不能直接外推到儿童。
3. **先观察再扩量。** 建议先让 10–20 名未见过项目的玩家无提示试玩，覆盖手机、单人和好友同桌。记录首次重生后能否自行购买并实际翻出双币、会否继续下一轮。此批用于找问题。第二批再按来源、设备、新老玩家分组观察首分钟及 1–3 分钟退出、次日回访和第 2–7 天游玩天数，参照 [Roblox Discovery](https://create.roblox.com/docs/discovery) 和后台同类基准。随机同桌和假玩家不能当作主动好友共玩。
4. **按结果决策。** 首翻前流失先查加载与入座，首升后流失先查重生目标，重生后没翻到双币先改引导。若玩家已顺利体验双币却连续两批很少主动继续或次日回来，暂停投放，先试一个可重复的同桌目标。回访与早退表现接近或优于可用同类基准、跨批稳定且无存档事故，再考虑扩量。

[现有埋点](../src/ReplicatedStorage/Systems/AnalyticsSystem/init.lua#L477)可观察 `coinflip_rebirth`、`coinflip_rebirth_upgrade` 的 `polishedStart` 一级、`coinflip_table_jackpot` 及翻币里程碑。自定义事件存在分桶合并，不能把事件总量相除当成新用户漏斗。建议在扩大测试前补齐「首次重生 → 首次双币结算 → 双币后再翻 10 次」的同用户有序漏斗，分开看自动和手动。留存用线上分群数据判断。
