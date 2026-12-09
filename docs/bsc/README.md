# BTC JR/SR · BSC 迁移测试候选版

基线为 `b4167e5`。本分支供工程验收，在本地 Anvil（31337）或 BNB Smart Chain 测试网（97）部署一套新实例。部署脚本会拒绝链 56。启动资产 tBTCB、tUSD 都是可自由领取的 18 位测试代币，交易池、喂价和库存服务使用模拟实现。

[已通过的测试、钱包实收和页面截图](TEST_RESULTS_ZH.md)

## 可测试的内容

- 两种资产的 18 位数量与独立的 18 位金库份额。BSC 使用专用 USD 金库实现，原始 8/6 位实现仍可部署。BSC Genesis 锁定份额、最低调仓量及 Controller 上限按资产单位换算。
- 金库直接兑换支持 Pancake V3 回调。测试池模拟双向成交。真实池可用容量、锚定资产脱锚时的成交与生产订单结算需另行验证。
- 网页支持测试币领取、只存 tBTCB 获得两座金库的份额和双边退出。测试分配为四分之一换 tUSD、四分之一铸 JR，余下 tBTCB 与 JR 一起向增强侧提供流动性。未用资产退回签名钱包。正式的最优分配策略需要用最终池的库存与价格另算。
- 报价通过钱包对真实路由执行 eth_call。页面列出各侧份额、各币种退款及最低到账量，按报价设置最多 0.5% 的输出容差。退出直接换成 tBTCB 的有效成本与这项容差是两个不同的数。
- Keeper 从本次部署生成专用配置，默认只读。公链 97 和 56 均禁止用本地解锁账户模式。治理、业务应急账户及多签交接沿用仓库已有流程。

## 本地验收

需要 Foundry、Solidity 0.8.24、Python 3 和 Node.js。克隆本分支后，在仓库根目录运行以下命令。

```bash
git submodule update --init --recursive
forge test test/BscMigration.t.sol -vv
node frontend/tests/bsc-profile.mjs
python -m unittest discover -s keeper_tests
```

打开两个终端。第一个运行下面的本地链，第二个运行部署脚本。本地账户由 Anvil 解锁，整个流程只支付本地测试 gas。请保留每秒出块设置，网页会等两次区块确认。

```bash
anvil --chain-id 31337 --block-time 1
```

```bash
export BSC_TEST_DEPLOYER=$(cast rpc --rpc-url http://127.0.0.1:8545 eth_accounts | python -c 'import json,sys; print(json.load(sys.stdin)[0])')
export BSC_WRITE_MANIFEST=true
forge script script/DeployBscTestnet.s.sol:DeployBscTestnet \
  --rpc-url http://127.0.0.1:8545 --sender "$BSC_TEST_DEPLOYER" --unlocked --broadcast
export BSC_TEST_MANIFEST="$PWD/out/bsc-test-manifest.json"
node frontend/server.mjs
```

用测试钱包打开 http://127.0.0.1:4173/bsc-test.html，钱包连本地链 31337，使用已获本地 gas 的测试账户。先领取 tBTCB，再授权本次额度、获取报价、核对两侧最低数量并签名。可用第二个账户重复存款，再交叉测试退出。页面显示退款、回执和各资产余额。每次部署只使用本次生成的地址清单。

另开终端生成 Keeper 的只读配置，在仓库根目录运行。把最后一个参数换成自己的测试地址。

```bash
mkdir -p .keeper
python -m script.bsc_test_keeper --manifest out/bsc-test-manifest.json \
  --rpc http://127.0.0.1:8545 --caller "$BSC_TEST_DEPLOYER" > .keeper/bsc-test.json
python -m keeper --config .keeper/bsc-test.json
```

## 在公开测试网重跑

将 RPC 指向链 97，先用 `cast chain-id --rpc-url "$BSC_TEST_RPC"` 确认。将 BSC_TEST_DEPLOYER 设为工程师控制并持有 tBNB 的测试账户。用 Foundry 已配置的测试 keystore 或硬件签名器取代本地的 `--unlocked`，先模拟，确认部署配置后再广播。连接网页前先检查交易回执及合约地址上的字节码。Keeper 传入同一个测试网的只读 RPC。桌面可以使用浏览器钱包；手机 WalletConnect 需要配置 FRONTEND_WALLETCONNECT_PROJECT_ID 并单独用真机验收。

## 主网仍需验收

用选定的真实 BSC 资产、喂价、交易池、CoW/Morpho 服务确认接口、价格与成交金额，给出每户直接退出和领取储备篮子的对账单，配置生产权限并完成独立审计。测试环境的报价或份额增长不能代表实际收益。详细条目见 [迁移改造清单](MIGRATION_ZH.md)。
