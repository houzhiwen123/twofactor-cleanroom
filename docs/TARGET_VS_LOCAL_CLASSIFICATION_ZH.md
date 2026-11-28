# 2Factor 复原项目：目标 1:1 与本地自研分类总表

## 1. 先说清楚“谁写的”

本仓库的 Solidity、Keeper 和前端代码均为本项目独立编写。没有任何一块应描述为“拿到 2Factor
源码后复制”。本报告中的 `1:1` 仅表示：**我们自己写的代码，在已经固定版本并覆盖的公开行为上，与
目标 2Factor 精确一致。**

因此需要同时看两个维度：

1. **代码来源**：全部为本地 clean-room 独立实现。
2. **行为证据**：分为目标已精确验证、目标部分已知、目标未知、本地安全增强和纯本地产品设计。

`1:1` 不表示源代码、编译字节码、内部架构或代理存储布局相同，也不表示所有未来状态都已经穷举。

## 2. 当前总数

版本快照：本地提交 `54ed1c3f1bcc1c0b52b3c6069e2406bf41f0a67b`，目标主参考区块 Base
`54,990,962`。

| 分类 | 数量 | 含义 |
|---|---:|---|
| `EXACT_1_TO_1` | 326 | 目标公开函数已有 ABI 和运行行为证据，本地实现按覆盖向量精确一致 |
| `UNKNOWN` | 69 | 目标有该入口，但仍有 ABI、成功/失败分支、事件、调用顺序或自然历史证据缺口 |
| 目标公开函数合计 | 395 | 本轮覆盖审计的目标函数总数 |
| `LOCAL_ONLY` | 11 | 本地公开扩展，目标 ABI 中没有，不计入 395 个目标函数 |
| `UNIMPLEMENTED` | 0 | 已知目标函数中已无完全缺失的入口 |

按目标公开函数计算，当前精确行为覆盖率为 `326 / 395 = 82.5%`。这只是**公开函数行为覆盖率**，
不能直接等同于上线准备度或安全审计完成度。

按资金风险分类：

| 风险层 | 已精确验证 | 未闭环 | 覆盖率 |
|---|---:|---:|---:|
| P0：直接影响资产 | 53 | 12 | 81.5% |
| P1：权限和配置 | 68 | 39 | 63.6% |
| P2：只读接口 | 205 | 18 | 91.9% |

机器可读的逐函数依据是 `evidence/target-final-function-coverage.json`；本文件是它的中文解释，
不替代该 JSON。

## 3. 分类标准

| 标记 | 判断标准 | 能否称为 2Factor 1:1 |
|---|---|---|
| `目标已验证` | 固定目标版本，验证 ABI、返回值、错误 selector、状态/余额变化；资金入口还要求事件或调用顺序证据 | 可以，但只限已覆盖分支 |
| `目标部分已知` | 已有一部分历史或 synthetic-fork 证据，但仍缺自然路径、边界或完整 ABI | 不可以 |
| `本地安全增强` | 已知目标更宽松，本地生产代码故意提前拒绝危险输入 | 不可以；这是有意差异 |
| `本地产品设计` | 目标公开协议中没有，或目标的私有运维实现不可观察 | 不可以 |
| `RESEARCH_ONLY` | 为研究目标宽松行为而写的隔离实现，不进入生产路径 | 只用于说明目标，不代表生产一致 |
| `UNKNOWN` | 没有足够公开证据 | 不可以猜测 |

## 4. 链上模块逐项状态

| 模块 | 主要职责 | 精确 / 目标总数 | 当前分类 | 还差什么 |
|---|---|---:|---|---|
| PerpBalancer | Funding、rollover 和流动性计划计算 | 6 / 6 | 目标公开函数全部已验证 | 无公开函数缺口 |
| Core Router | Bond/tranche 基础路由 | 6 / 6 | 目标公开函数全部已验证 | 无公开函数缺口 |
| UniswapV3DexStrategy | 报价、最大成交、交易和部分成交退款 | 14 / 14 | 目标公开函数全部已验证 | 目标独有错误集合仍不代表源码/字节码相同 |
| Inventory | 库存、闪电贷回调和结算边界 | 19 / 19 | 目标公开函数全部已验证 | 无公开函数缺口 |
| Perp/USD Swap Router | Perp SR 与 USD 路由 | 2 / 2 | 目标公开函数全部已验证 | 无公开函数缺口 |
| USD SingleAssetRouter | USD 单币存取入口 | 2 / 2 | 目标公开函数全部已验证 | 无公开函数缺口 |
| UnderlyingOracle | cbBTC 价格读取与缓存 | 8 / 8 | 目标公开函数全部已验证 | 无公开函数缺口 |
| UnderlyingSingleAssetRouter | JR/SR 单币存取路由 | 2 / 2 | 目标公开函数全部已验证 | 无公开函数缺口 |
| UnderlyingPerpVault | cbBTC+Perp JR/SR 通用 Vault | 49 / 49 | 目标公开函数全部已验证 | 无公开函数缺口 |
| PerpController | 协议中枢：mint/redeem、Funding、rollover、upkeep、cap | 51 / 58 | 核心运行路径大部分已验证 | 自然历史 `mint2`；初始化/所有权入口的完整分支 |
| USD Vault | USDC+Perp SR Vault、session、调仓和管理 | 62 / 69 | 用户和管理核心大部分已验证 | 3 个 getter ABI、所有权入口、`updateSwapper` |
| BondsManager | Bond 创建、存入、提前赎回、到期结算 | 28 / 40 | 核心资产路径已验证 | 管理入口、所有权入口、`bondsData` 返回 ABI |
| BondIssuer | 定时发行与到期清理 | 12 / 20 | 发行/维护核心已验证 | 初始化、配置和所有权完整分支 |
| FeePolicy | 动态费率、Funding 金额、AUM/协议费 | 10 / 20 | 核心计算函数已验证 | 初始化、曲线/费用配置 setter 和所有权完整分支 |
| Perp JR | JR 份额及储备篮子 | 21 / 31 | 常规路径已验证 | 5 个资金入口为有意安全差异；另有所有权入口缺口 |
| Perp SR | SR 份额及储备篮子 | 19 / 28 | 常规路径已验证 | 4 个资金入口为有意安全差异；另有所有权入口缺口 |
| Tranche | 每期 Senior/Junior ERC20 份额 | 15 / 19 | ERC20 和主要 Bond 路径已验证 | 初始化和所有权完整分支 |
| PairRouter | JR/SR 或 USD/Perp 成对入口 | 0 / 2 | 运行行为大部分已复原，但没有可确认的目标 Solidity ABI | 原始函数签名、非零 recipient 自然交易、部分自然 upkeep 状态 |

“目标公开函数全部已验证”只表示该模块在覆盖表中的所有目标函数行均为 `EXACT_1_TO_1`；不表示
它与目标拥有相同的内部合约拆分、存储槽或字节码。

## 5. 目前真正影响资金的 12 个未知/差异入口

| 模块 | 数量 | 入口 | 当前真实情况 |
|---|---:|---|---|
| Controller | 1 | `mint2(...)` | synthetic-fork 边界已测；5.33M 区块的 OpFees 交易子集中没有顶层真实向量，更广的 transfer 扫描受公开 RPC 限制，不能标成完整 1:1 |
| PairRouter | 2 | 观察到的 16-word deposit、15-word redeem selector | calldata 和大量运行行为已解码；原始 Solidity 签名及指定非零 recipient 的自然向量仍未知 |
| Perp JR | 5 | `bondDepositsForRollover`、`handleTransferReservesIn`、`recover`、`registerTranche`、`transferReservesTo` | 研究实现可复现目标的宽松行为；生产实现故意增加 manager/tranche 合法性检查 |
| Perp SR | 4 | `handleTransferReservesIn`、`recover`、`registerTranche`、`transferReservesTo` | 同上，生产实现选择更严格的资产检查 |

后两组不是“我们不知道怎么写”，而是**目标兼容与生产安全发生冲突**：

- `RESEARCH_ONLY` 版本用于证明目标怎样运行；
- 生产 `PerpToken` 保留更严格的 canonical manager/tranche 校验；
- 因此生产代码不能声称这些入口 1:1，但也不应为了数字好看而删除安全保护。

## 6. 其余 57 个 UNKNOWN 是什么

这些缺口不会都直接影响普通用户资金，主要分为两类。

### 6.1 权限、初始化和配置入口：39 项

| 模块 | 未闭环入口 |
|---|---|
| BondIssuer | `init`、`updateBondConfig`、`updateIssuanceTimingConfig` 及所有权转移/放弃流程 |
| BondsManager | `init`、资产/issuer 增删、`updateOracle` 及所有权流程 |
| Controller | `init` 及所有权流程 |
| FeePolicy | `init`、AUM/协议费/曲线/Funding 参数更新及所有权流程 |
| Perp SR/JR | 所有权接受、转移和放弃的完整目标事件/错误优先级 |
| Tranche | `init` 及所有权转移/放弃流程 |
| USD Vault | `updateSwapper` 及所有权转移/放弃流程 |

这里不少入口很可能使用标准 OpenZeppelin 行为，但“看起来一样”不等于已经做完目标黑盒取证，所以仍
保留 `UNKNOWN`。

### 6.2 只读返回与 ABI：18 项

主要是各模块的 `owner()`、`pendingOwner()`，以及以下结构/类型差异：

- BondsManager `bondsData(bytes32)`：目标返回展开字段，本地 ABI 返回 tuple struct；
- USD Vault `eqDRRange()`：目标返回两个 `uint96`，本地返回一个 tuple；
- USD Vault `underlyingUnitAmt()`、`usdUnitAmt()`：目标是 `view uint96`，本地是 `pure uint256`。

它们通常不改变资产，但会影响严格 ABI 兼容、前端生成和第三方集成。

## 7. 明确属于我们自己设计的链上代码

| 本地模块/入口 | 用途 | 与目标关系 |
|---|---|---|
| `GenesisSeeder` | 首次注资、锁定最小份额、JR VM top-up 和防重复初始化 | `LOCAL-CLEANROOM/BNB-DESIGN`；不是目标 Genesis 复刻 |
| `ProtocolTimelock` | Safe 多签提案、至少一天延迟、无零延迟管理员后门 | `BNB-DESIGN`；目标公开行为未用于证明该治理拓扑 |
| `RolloverPlanGuard` | 在 Controller 执行 planner 输出前做资产、配对和额度防御校验 | 本地安全增强；不是目标独立模块 |
| `PerpMath` 外部拆分 | 把 Controller 纯计算搬出以控制 EIP-170 尺寸 | 架构是本地设计；内部公式可来自目标已验证行为 |
| USD Vault `initLocal` | 旧本地部署的六参数初始化 | `LOCAL_ONLY` |
| USD Vault `initExecution` | 带 DEX/Oracle/Swapper 的本地部署初始化 | `LOCAL_ONLY` |
| Perp 的 `bondsManager`、`isJunior`、`trancheTokens` getter | 本地部署和检查便利接口 | `LOCAL_ONLY` |
| Perp `handleMint2TrancheIn` | 本地 Controller/Perp 协作扩展 | `LOCAL_ONLY` |
| SR 暴露的 `bondDepositsForRollover` | 基类带出的本地公开入口，目标 SR ABI 没有 | `LOCAL_ONLY` |

以上共形成覆盖表中的 11 个 `LOCAL_ONLY` 公开函数。它们可以是好设计，但不能算作 2Factor 复原度。

## 8. 明确属于我们自己设计的链下产品

| 模块 | 已经完成什么 | 证据边界 |
|---|---|---|
| Python Keeper | 固定区块模拟、任务排序、RPC 故障切换、单飞提交、receipt 对账、部署 codehash 校验、混沌测试 | 维护函数 selector 和 permissionless 事实可来自目标；调度、重试、监控、签名适配器全部是我们的设计 |
| 前端 | 8 个研究路由、响应式布局、只读报价、失败 selector、固定公开快照 | 路由文字/公开字段可标目标观察；HTML/CSS/JS、布局实现、模拟状态和所有交互逻辑都是本地实现 |
| 本地一键部署 | 24 个组件、Anvil 生命周期、manifest 和 Keeper 联调 | 全部是 `LOCAL-CLEANROOM/BNB-DESIGN` |
| Mock、fixture、probe | 复现边界、差分和失败路径 | 测试/证据工具，不是生产协议，也不是目标模块 |

当前前端是只读研究界面，不连接钱包、不签名、不广播。因此它既不是目标 2Factor 前端的 1:1
复制，也不是可供真实用户交易的生产前端。

## 9. 一个容易误解的特殊点：USD Vault 存储

USD Vault 的公开管理行为现在已经大范围对齐目标，但早期本地版本把 `perpSr` 与 `underlying` 的应用
存储顺序冻结成了与目标相反的顺序。本轮没有破坏本地旧槽位，而是继续兼容本项目部署。

结论：

- 对本项目**全新部署**和已覆盖公开调用，可以使用当前 clean-room 实现；
- 不能把它当作目标线上 USD Vault 代理的直接升级 implementation；
- “函数行为一致”与“代理存储可直接替换”必须分开表达。

## 10. 以后什么条件下才能改成 1:1

任何 `UNKNOWN` 只有同时满足以下条件，才能改为 `EXACT_1_TO_1`：

1. 固定 chainId、区块、代理、implementation 和 codehash；
2. 固定目标 ABI 或至少固定 selector 和完整 calldata/returndata；
3. 覆盖成功、失败、权限、零值、边界和一单位取整；
4. 比较返回值、错误 selector、事件顺序、外部调用顺序、余额、供应量和存储状态；
5. 本地实现存在对应回归测试，并与目标逐单位一致；
6. 证据报告明确区分自然历史、synthetic fork 和纯本地构造。

不满足这些条件时，即使本地代码已经能运行，也只能标为“本地实现”或 `UNKNOWN`。

## 11. 下一步优先级

如果目标仍是尽量接近 2Factor，顺序应为：

1. 先处理 12 个 P0 资金入口，但不要为追求数字而移除 PerpToken 的生产安全保护；
2. 闭环 FeePolicy、Controller、Bond 层的初始化和管理员配置入口；
3. 修正 USD Vault 三个 getter 与 BondsManager `bondsData` 的精确 ABI；
4. 最后补标准所有权函数的目标事件和错误优先级；
5. 1:1 证据闭环后，再单独推进生产前端、Signer、多签治理、监控和外部安全审计。

## 12. 权威资料顺序

发生文档冲突时按以下顺序判断：

1. `evidence/target-final-function-coverage.json`：逐函数机器可读状态；
2. `evidence/TARGET_FINAL_FUNCTION_COVERAGE.md`：当前覆盖总表；
3. 各专项 `evidence/*.md` 和固定 Foundry probe；
4. 本文件：面向项目管理的中文分类；
5. 旧 Phase/Round 报告：仅代表当时阶段，不应覆盖更新后的证据。
