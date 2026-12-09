# BTC JR/SR 协议迁到 BNB Smart Chain 的改造与验收

2026 年 12 月 9 日 · 代码基线 `fix/market-vault-security-144c064` 的 `b4167e5`。范围为在 BSC 独立启动一套新协议。以下核查来自源码、仓库中的历史测试记录及公开接口资料。本次未部署 BSC 合约，未用 BSC 资金执行交易。

## 给项目负责人的结论

JR/SR 的受偿顺序、JR 约 1.33 倍的目标、发行和到期规则，以及资金费和偏离费的计算逻辑，可以作为 BSC 版本的起点。换链会改变每枚代币在程序里的整数表示、交易在哪个池成交、用什么价格估值、由谁签名以及每户实际可退出的金额。这几项决定现有程序能否直接使用。

建议先在固定区块的 BSC 主网副本上，验证选定资产、真实喂价和真实交易池；公开测试网再验收钱包、网页、Keeper 和多签协作。测试币和模拟池能演练流程，首期容量和滑点要用真实池的结果定。若另有旧链真实客户余额需要迁移，还需单独制定迁移与两链总账核对方案。

## 一、合约与金额

| 优先改动 | 工程师要交付什么 | 怎么看出改对了 |
|---|---|---|
| 双边金额单位 | 确认 BSC 上两枚代币的合约地址、发行或锚定方式、实际 decimals。改 `UsdVault` 和 `Inventory` 的 6/8 位校验与常量，改全部估值、预算、订单、买卖上下限、份额和退款运算。`UsdVault` 至少四处直接使用 `1e20`。 | 保留 8/6 回归，加入实际 BSC 精度组合。以同一价格和相同人类可读金额比较两组份额价值、成交限制和退款，为小额取整给出明确界限。 |
| 数量型参数与冷启动 | 逐项重算 Controller 的规模上限、清理小额余额的门槛和 JR 最低预留，金库最小调仓量，以及 Genesis 的最低初始份额、锁定份额、种子金和 JR 补资。区分底层币单位、分层凭证单位和金库份额单位。 | 若要保留 0.001 BTC 门槛，8 位填 100,000，18 位填 1,000,000,000,000,000。价值型门槛如 USD 金库的 `50e18` 仍表示 50 美元，费率、时间和杠杆倍率应维持原定义。 |
| 核心与收费参数 | `PerpToken` 和固定期限凭证会读取底层精度，底层金库也读取单位。复用分层和滚仓逻辑，复验小额、大额与多轮的取整。为 BSC 单独冻结费率、收费对象和接收地址。仓库冻结的 Base 参考配置里两侧 AUM 费和协议抽成都为零。 | 用每侧链上读取值对照产品口径。若要实现之前讨论的年费 0.5%，另行确定收 JR、SR 还是两侧，以及年费如何换算成合约周期参数，独立重算客户与平台的实际金额。 |

**一个能发现错误的算例。** 假设两枚代币都是 18 位，1 BTCB 的测试价为 100,000 美元。旧代码 `_directMint` 里用于算最大稳定币卖出量的表达式，以 1 BTCB 为输入、沿用 `1e20` 除数时，结果只等于 1,000 枚稳定币；新单位下应为 100,000 枚（设稳定币为 1 美元，暂不计费和滑点）。这是单个公式的复算。原版会先在初始化时拒绝 18 位资产。工程师应把这个例子固定成回归测试，并对卖出 BTC、最少到账和份额估值做反向验证。

代码依据见 [美元金库的精度检查](https://github.com/houzhiwen123/twofactor-cleanroom/blob/b4167e555ef7d43a6905ca6b16323a05c9ba9bb1/src/vault/UsdVault.sol#L274)、[美元金库的兑换公式](https://github.com/houzhiwen123/twofactor-cleanroom/blob/b4167e555ef7d43a6905ca6b16323a05c9ba9bb1/src/vault/UsdVault.sol#L791)、[库存合约](https://github.com/houzhiwen123/twofactor-cleanroom/blob/b4167e555ef7d43a6905ca6b16323a05c9ba9bb1/src/inventory/Inventory.sol#L74)、[Controller 初值](https://github.com/houzhiwen123/twofactor-cleanroom/blob/b4167e555ef7d43a6905ca6b16323a05c9ba9bb1/src/controller/PerpController.sol#L176)、[Genesis 份额门槛](https://github.com/houzhiwen123/twofactor-cleanroom/blob/b4167e555ef7d43a6905ca6b16323a05c9ba9bb1/src/deploy/GenesisSeeder.sol#L25)、[费率配置决议](https://github.com/houzhiwen123/twofactor-cleanroom/blob/b4167e555ef7d43a6905ca6b16323a05c9ba9bb1/docs/TARGET_DIVERGENCE_DECISIONS_ZH.md#L95)。代币精度示例见 [BTCB](https://bscscan.com/token/0x7130d2a12b9bcbfae4f2634d864a1ee1ce3ead9c) 和 [Binance-Peg BSC-USD](https://bscscan.com/token/0x55d398326f99059ff775485246999027b3197955)。

## 二、报价、成交和库存

| 模块 | 已核实的实现与 BSC 改动 | 验收 |
|---|---|---|
| BTC 与稳定币价格 | `CachedOracle` 从喂价合约读取精度、检查更新时间并统一换成 18 位。替换 BTC、稳定币喂价地址，按各自数据源的更新规则设置过期时间。Base 的排序器参数要按 BSC 的实际架构重新配置。BTC/USD 喂价可能仍正常，而 BTCB 的市场价格已脱锚。 | 指定并验证 BTCB 与 BTC 报价偏离时的停单策略、稳定币脱锚和过期数据的处理。确认链上读价及交易内临时缓存能工作，分别记录哪些操作会被拒绝、客户仍能走哪种退出路径。 |
| 金库和双边入口使用的交易池 | 当前策略校验交易对并读精度，成交时使用 Uniswap V3 的回调。如果选相同接口的池，先验证目标池。若选 PancakeSwap V3，需要对应的回调和池接口适配器，并校验回调来自获准的池。当前报价按活跃流动性估算，大单可能跨多个价格区间。 | 固定区块，用候选池双向模拟成交，列出小额、计划单笔上限、超过上限三档的预期与实际到账、费率、滑点和失败行为，再设池子最低深度和金库单次额度。 |
| CoW 库存结算和 Morpho 闪电贷 | 部署脚本给金库、资产、路由、结算、出借方和授权方共九项提供了 Base 默认值。BSC 应要求显式填写与核对部署字节码，核对订单签名的链和结算合约、回调与还款、订单执行服务是否承接选定资产。 | 在 BSC 环境完成一笔从报价到净额回库的模拟结算。若首版只支持直接走池的路径，需显式实现与测试这种配置；当前执行初始化器要求非零 swapper，不得填占位地址来通过启动。 |

代码与文档见 [喂价和时效](https://github.com/houzhiwen123/twofactor-cleanroom/blob/b4167e555ef7d43a6905ca6b16323a05c9ba9bb1/src/oracle/CachedOracle.sol#L21)、[金库价格约束](https://github.com/houzhiwen123/twofactor-cleanroom/blob/b4167e555ef7d43a6905ca6b16323a05c9ba9bb1/src/vault/UsdVault.sol#L846)、[交易池策略](https://github.com/houzhiwen123/twofactor-cleanroom/blob/b4167e555ef7d43a6905ca6b16323a05c9ba9bb1/src/strategy/UniswapV3DexStrategy.sol#L36)、[现有回调](https://github.com/houzhiwen123/twofactor-cleanroom/blob/b4167e555ef7d43a6905ca6b16323a05c9ba9bb1/src/strategy/UniswapV3DexStrategy.sol#L168)、[库存部署默认值](https://github.com/houzhiwen123/twofactor-cleanroom/blob/b4167e555ef7d43a6905ca6b16323a05c9ba9bb1/script/DeployInventory.s.sol#L8)、[执行依赖](https://github.com/houzhiwen123/twofactor-cleanroom/blob/b4167e555ef7d43a6905ca6b16323a05c9ba9bb1/src/vault/UsdVault.sol#L223)、[PancakeSwap 池接口](https://github.com/pancakeswap/pancake-developer/blob/master/docs/pages/contracts/v3/pancakev3pool.md) 和 [Chainlink 对锚定资产喂价的说明](https://docs.chain.link/data-feeds/selecting-data-feeds)。

## 三、网页、机器人和部署

| 模块 | 必须落实的改动与交付 |
|---|---|
| 网页与钱包 | 钱包默认 Base，WalletConnect 固定为 `eip155:8453`，前端运行服务还把非 Base 网络当成本地网络。把网络、代币地址/精度、路由、浏览器和 RPC 放进按链隔离的部署清单，保留服务端受控 RPC 和网络校验。BSC 测试网是 97/tBNB，主网是 56/BNB。从 BSC 部署区块重建债券库存索引，隔离交易记录。用手机和桌面钱包实际验收切链、授权、签名与回执。 |
| 只存 BTC、两边做市 | 网页 Both 卡仍是预览。PairRouter 接受分配金额和两侧最低份额，因此要接上真实的拆分报价、授权与签名。以目标比例和当前两库库存算出这笔交易的分配。前端要分别显示两座金库的最低份额、可能退回的各类资产、退出时可直接换回的 BTCB，或按原资产领取的篮子。 |
| Keeper 及治理 | Keeper 默认链 ID 为 8453，禁止本地解锁账户模式的规则只列了两条 Base 链。按网络明确本地与公链模式，BSC 采用独立签名、备用读 RPC、BNB 余额告警和按链隔离的任务状态。日常调仓地址与合约的应急 keeper 分离。Controller 的暂停和改规模上限权限都归合约 keeper。升级权限、参数管理、应急多签与部署者权限逐项读回核对。 |
| 公链部署与首笔资金 | 当前本地脚本可改时间、铸测试币，还会创建模拟池与模拟库存。另写 BSC 部署脚本和测试网/主网两份清单，记录代码版本、代理和实现、管理员、喂价、池、部署区块及所有初始化参数。真实资产由项目方出资，按暂停状态完成初始分层、JR 补资和金库注资，核对权限、资产、份额及退款后再开入口。 |

依据见 [网页链配置](https://github.com/houzhiwen123/twofactor-cleanroom/blob/b4167e555ef7d43a6905ca6b16323a05c9ba9bb1/frontend/runtime.mjs#L351)、[WalletConnect 链配置](https://github.com/houzhiwen123/twofactor-cleanroom/blob/b4167e555ef7d43a6905ca6b16323a05c9ba9bb1/frontend/src/walletconnect-runtime.js#L5)、[Both 卡片](https://github.com/houzhiwen123/twofactor-cleanroom/blob/b4167e555ef7d43a6905ca6b16323a05c9ba9bb1/frontend/src/app.js#L707)、[双边入口与限额](https://github.com/houzhiwen123/twofactor-cleanroom/blob/b4167e555ef7d43a6905ca6b16323a05c9ba9bb1/src/router/PairRouter.sol#L65)、[Keeper 配置](https://github.com/houzhiwen123/twofactor-cleanroom/blob/b4167e555ef7d43a6905ca6b16323a05c9ba9bb1/keeper/config.py#L162)、[部署演练](https://github.com/houzhiwen123/twofactor-cleanroom/blob/b4167e555ef7d43a6905ca6b16323a05c9ba9bb1/script/DeployGenesisLocal.s.sol#L89)、[管理员交接](https://github.com/houzhiwen123/twofactor-cleanroom/blob/b4167e555ef7d43a6905ca6b16323a05c9ba9bb1/docs/GOVERNANCE_HANDOVER.md) 和 [BNB Chain 官方网络配置](https://docs.bnbchain.org/bnb-smart-chain/developers/wallet-configuration/)。

## 四、项目负责人验收时要看的三份证据

1. **固定区块的 BSC 主网模拟报告。** 记录区块、真实代币/喂价/池/结算地址、代码版本，列出原始整数和人类可读金额。重点看同一笔 1 BTCB 在报价、金库记账、池中成交和钱包回款四处是否一致。核实实际交易 gas 和合约部署大小。
2. **两个钱包的独立对账单。** A 只存测试 BTCB、同时进入两库，B 后进入。跨一次调仓与一次滚仓，分别部分和全部退出，再交换退出顺序。用独立表格从期初资产、总份额、资金费、铸赎费、滑点及取整推算每户应得，列出钱包实收与差异归属。对各个资产分别守恒。覆盖一侧资金紧张、报价过期、机器人离线、重复提交和切换 RPC。
3. **按退出方式列出的可成交金额表。** 同一仓位分别测直接取 BTCB 和取回储备篮子，列实际币种、数量、费用和最低到账。仓库曾记录某个本地状态下，配对仓位直接退出成 cbBTC 的不同规模有效成本约 73.88% 至 83.69%；另一个指标是同状态下单侧 SR 全退成篮子的费用约 23.44%。它们是特定路径的历史压力结果。用最终 BSC 参数、成交池和种子金重新测，不能引用这些数字为 BSC 定价。见 [历史退出验证与逐路径数据](https://github.com/houzhiwen123/twofactor-cleanroom/blob/b4167e555ef7d43a6905ca6b16323a05c9ba9bb1/evidence/EXIT_READINESS_CLOSURE.md)。

以上三项完成后，再按冻结的 BSC 代码和依赖做独立审计、整改复测和限额试运行。BSC 交易池、最终稳定币、首期金额及可接受的退出成本仍由项目方确定。
