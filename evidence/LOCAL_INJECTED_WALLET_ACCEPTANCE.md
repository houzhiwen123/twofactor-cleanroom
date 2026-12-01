# Local injected-wallet acceptance

Classification: `LOCAL-CLEANROOM / SYNTHETIC-LOCAL`. This is not target 2Factor evidence and no
public-chain transaction was sent.

Date: 2026-12-01 (Asia/Shanghai)

## Environment

- Wallet: MetaMask browser extension, disposable test account.
- Frontend: `http://127.0.0.1:4174`.
- RPC: `http://127.0.0.1:8546` (loopback only).
- Chain: `Factor Cleanroom Local`, chain ID `31337` (`0x7a69`).
- Deployment: `.keeper/wallet-acceptance/deployment.json`.
- Transaction mode: enabled; WalletConnect mode: disabled.

## Observed result

| Check | Result |
|---|---|
| Connect the injected account to the local frontend | PASS |
| Add the dedicated local network without replacing Base RPC | PASS |
| Switch from Base to chain ID 31337 | PASS |
| Frontend displays the connected account | PASS |
| Read deployed Perp/Vault balances through MetaMask | PASS (zero natural balance) |
| Signature requested | NO |
| Token approval requested | NO |
| Transaction broadcast | NO |

The Portfolio changed from `Loading wallet balances...` to concrete zero balance rows after the
network switch. MetaMask displayed `Factor Cleanroom Local`, confirming the wallet and frontend
were bound to the same loopback deployment.

## Regression

- `npm run check`: PASS.
- Base-compatible RC path against loopback chain ID 8453: PASS.
- Local chain metadata and `wallet_addEthereumChain` payload are covered by unit tests.

This closes injected-wallet connection, network addition/switching, and read-only balance loading.
It does not constitute approval for signatures, token approvals, or protocol transactions.
