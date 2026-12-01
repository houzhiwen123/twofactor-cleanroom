# Desktop wallet acceptance

## Scope

This acceptance run used Google Chrome and the installed MetaMask desktop extension against the local clean-room deployment only:

- frontend: `http://127.0.0.1:4175`
- RPC: `http://127.0.0.1:8546`
- chain ID: `31337` (`Factor Cleanroom Local`)
- deployment manifest: `.keeper/wallet-acceptance/deployment.json`
- manifest SHA-256: `83187a4fa2399cbc050199139905736114f2dfef7f3e8eb7835b007c3deabae8`
- baseline commit: `8a0f40f42911dd9fb774797403dbeb5250978ae9`

No public-chain transaction was sent. No private key was read, no signature was exported, and no real asset was moved.

## Results

The following desktop injected-wallet paths passed:

1. MetaMask provider discovery.
2. Local network and chain-ID match.
3. Account connection with only the redacted account `0x8acf…8646` retained in evidence.
4. Connection recovery after browser reload.
5. Explicit disconnect followed by reconnect.
6. Local Junior direct-mint quote simulation.
7. `minOut + 1` revert-boundary simulation.
8. User rejection of the MetaMask approval request; the dapp displayed `FAILED / Wallet request rejected by user` and did not report a new confirmed transaction.
9. A newly submitted local approval transaction, redacted as `0x1358…52b3`, confirmed with 17 confirmations.
10. A newly submitted local protocol mint, redacted as `0xbf28…1463`, confirmed with 17 confirmations.
11. Browser-refresh recovery of the confirmed protocol journal (`JOURNAL RECOVERED`).
12. Portfolio refresh against the active deployment manifest.

The accepted mint used `0.001` test cbBTC. The quote returned `79.9866` cbBTC-Jr at a displayed `0.0166%` fee, and its `minOut + 1` simulation reverted. After confirmation and reload, Portfolio showed `79.9866` cbBTC-Jr, a `0.00100 BTC` claim, and `$79.99` total value.

## Defects found and closed

### DESKTOP-WALLET-001 — explorer link without an explorer

Local chains have no block explorer. The UI nevertheless rendered `/null/tx/<hash>`. Transaction hashes now render as non-clickable text when the deployment has no valid HTTP(S) explorer URL.

### DESKTOP-WALLET-002 — stale journal across deployments

The transaction journal was keyed only by chain ID and account. A fresh deployment on the same local chain could therefore display an older deployment's journal. The journal binding now includes a deployment fingerprint derived from the Controller address and deployment block hash (or block-number fallback).

Unit coverage fixes both boundaries: no explorer produces no URL, and a different deployment fingerprint cannot load the prior journal.

## Open desktop findings

### DESKTOP-WALLET-003 — account switch leaves stale dapp identity

MetaMask was switched from the connected Account 1 to an existing, unconnected Account 2. MetaMask correctly displayed Account 2 as unconnected, but the dapp continued to display Account 1 and Account 1's recovered transaction journal, including after browser reload. This is a failed acceptance case and remains open.

### DESKTOP-WALLET-004 — wrong network is not surfaced

MetaMask was switched from `Factor Cleanroom Local` to `BNB Smart Chain Testnet`. The dapp continued to display `LOCAL DEVNET` and the prior connected account rather than an explicit wrong-network state or switch-network action. The wallet was restored to `Factor Cleanroom Local` after the test. This is a failed acceptance case and remains open.

## Remaining acceptance gaps

The desktop local approval, protocol transaction, confirmation, journal recovery, and portfolio update are accepted. Account switching and wrong-network handling failed and remain open. Locked-wallet behavior was not run because locking the extension would require a password-mediated manual unlock. Mobile WalletConnect and hardware-wallet acceptance also remain outside this run. The existing 20-case mobile/hardware record remains `NOT_ACCEPTED`; desktop MetaMask results must not be used to mark those cases as passed.

Machine-readable evidence: `frontend/fixtures/desktop-wallet-acceptance-status.json`.
