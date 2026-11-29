# 生产候选前端说明

## 定位

这是我们自己编写的 clean-room 前端。信息架构和用户操作顺序参考 2Factor 已公开页面，
但不复制对方源码、bundle、Logo、字体或图片，也不连接对方合约。所有可执行交易只读取
我们自己的部署清单。

证据来源：

- `fixtures/target-public-route-observations.json`：公开路由、文字和断开钱包状态；
- `fixtures/local-browser-layout.json`：我们自己的报价与响应式页面；
- `fixtures/local-failure-state-matrix.json`：RPC、清单、余额、回滚和暂停状态；
- `fixtures/local-production-wallet.json`：模拟钱包的授权、提交和确认全过程。

## 两种运行模式

| 模式 | 默认 | 能力 |
|---|---:|---|
| `preview` | 是 | 本地状态读取、报价、calldata、revert selector、minOut 边界；不访问钱包 |
| `enabled` | 否 | 注入式 EIP-1193 钱包、Base 网络校验、授权、最终模拟、gas 估算、提交和 receipt 确认 |

交易模式必须由服务器显式设置 `FRONTEND_TRANSACTION_MODE=enabled`。页面不会读取私钥、
助记词或服务器 signer。每个授权和主交易都由用户在钱包内确认。

## 用户调用矩阵

| 页面选择 | Mint | Redeem | 链上保护 |
|---|---|---|---|
| Direct | cbBTC → Controller `flashMint2` | Perp → Controller `flashRedeem2` | 合约 `minOut` |
| Vault | cbBTC + Perp → Vault `deposit` | Notes → Vault `redeem` | ABI 无 `minOut`；发送前强制模拟并明确告警 |
| Router | cbBTC → SingleAsset Router | Notes → SingleAsset Router → Controller | 合约 `minOut` + `maxIters` |

交易步骤统一为：

```text
报价 → 用户复核 → allowance 检查 → 必要时精确授权
     → 主交易 eth_call → gas 估算 → 钱包确认 → 等待 receipt → 刷新余额
```

## 已实现页面

- Markets、Junior、Senior、Portfolio、Dashboard；
- Keepers 的 Get Started、Manage Vaults、Activity 公开结构；
- Junior/Senior 的 Direct、Vault、Router 报价和执行面板；
- 连接钱包后的 cbBTC、SR、JR、Junior Notes、Senior Notes 余额；
- 暂停、RPC 故障、ABI 清单不兼容、余额不足和 revert selector 展示；
- 桌面与移动端布局。

## 安全边界

- 后端只监听 `127.0.0.1`，运行时 RPC 只允许 loopback；
- 服务端只做读取和报价，不持有 signer；
- `eth_sendTransaction`、网络切换和网络添加只存在于 `src/wallet.js`；
- 禁止 raw transaction、`personal_sign`、`eth_signTransaction` 和权限提升请求；
- 每个主交易在发送前用当前钱包地址重新 `eth_call`；
- Direct/Router 使用向下取整的用户 slippage floor；
- Vault ABI 没有 `minOut`，前端不得伪装成有链上滑点保护。

## 验收

当前自动化覆盖：

- 8 个公开路由 × 桌面/移动端；
- 6 个真实本地合约报价场景；
- 10 个失败状态；
- 6 类交易计划（Direct/Vault/Router × Mint/Redeem）；
- 浏览器内完整模拟钱包流程：授权、提交、确认；
- 全部页面无横向溢出。

运行：

```sh
cd frontend
npm run production-check
npm run check
```

## 还不能宣称“真实资金生产就绪”的部分

1. 尚未使用经外部审计并正式部署到 Base 的生产地址；
2. 当前只支持浏览器注入式钱包，尚未接 WalletConnect；
3. 缺少独立的交易仿真供应商、监控、告警和事故开关；
4. 整套协议仍需专业智能合约审计与前端供应链审计；
5. 2Factor 未公开或没有天然历史证据的连接钱包细节仍标记为 `UNKNOWN`，不会猜测。

因此当前准确名称是“生产候选前端”，不是“已经可以接真实资金的生产前端”。
