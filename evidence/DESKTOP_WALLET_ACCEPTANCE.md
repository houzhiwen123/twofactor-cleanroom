# Desktop wallet acceptance

## Scope

This acceptance run used Google Chrome and the installed MetaMask desktop extension against the local clean-room deployment only:

- frontend: `http://127.0.0.1:4174`
- RPC: `http://127.0.0.1:8546`
- chain ID: `31337` (`Factor Cleanroom Local`)
- deployment manifest: `.keeper/wallet-acceptance/deployment.json`
- manifest SHA-256: `2e97d712c2c36f126e5c4bfa27fa2f201727a1741d489a54f735eda69e9498f4`
- baseline commit: `e12cc523709e61ae01257fe709794d7e1513f5b4`

No public-chain transaction was sent. No private key was read, no signature was exported, and no real asset was moved.

## Results

The following desktop injected-wallet paths passed:

1. MetaMask provider discovery.
2. Local network and chain-ID match.
3. Account connection with only the redacted account `0x8acf…8646` retained in evidence.
4. Connection recovery after browser reload.
5. Explicit disconnect followed by reconnect.
6. Local Junior direct-redeem quote simulation.
7. `minOut + 1` revert-boundary simulation.
8. User rejection of the MetaMask approval request; the dapp displayed `FAILED / Wallet request rejected by user` and did not report a new confirmed transaction.
9. Portfolio refresh against the active deployment manifest.

A previously confirmed journal entry with seven confirmations was visible before this run. It was not submitted during this acceptance and is not counted as a new confirmation.

## Defects found and closed

### DESKTOP-WALLET-001 — explorer link without an explorer

Local chains have no block explorer. The UI nevertheless rendered `/null/tx/<hash>`. Transaction hashes now render as non-clickable text when the deployment has no valid HTTP(S) explorer URL.

### DESKTOP-WALLET-002 — stale journal across deployments

The transaction journal was keyed only by chain ID and account. A fresh deployment on the same local chain could therefore display an older deployment's journal. The journal binding now includes a deployment fingerprint derived from the Controller address and deployment block hash (or block-number fallback).

Unit coverage fixes both boundaries: no explorer produces no URL, and a different deployment fingerprint cannot load the prior journal.

## Remaining acceptance gaps

This run does not close account switching, wrong-network recovery, locked-wallet behavior, a newly confirmed transaction, mobile WalletConnect, or hardware-wallet acceptance. The existing 20-case mobile/hardware record remains `NOT_ACCEPTED`; desktop MetaMask results must not be used to mark those cases as passed.

Machine-readable evidence: `frontend/fixtures/desktop-wallet-acceptance-status.json`.
