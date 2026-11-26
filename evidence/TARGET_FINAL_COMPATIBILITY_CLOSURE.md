# Target final compatibility closure — Oracle priority, double recover and PairRouter recipient

## Scope and safety

This closure uses public Base data at fixed historical blocks, local Foundry forks and local
clean-room tests only. It uses no wallet, private key, signature, broadcast transaction, target
storage mutation, or manufactured target balance. Baseline commit: `a9455f69a5b639dde306b27e66be951c2a73ce67`.

| Version item | Locked value |
|---|---|
| Chain / main fork block | Base `8453` / `54,990,962` |
| Controller proxy / implementation | `0x682F3a053B0260daD4EbEee3924B1618B330A200` / `0x16e324bae2098317477129a5e71f770bff51f02a` |
| Controller implementation codehash | `0xc18d3bcb6fb9e0f54b93f7d431901e13ee879a86502da786841e2f12d9606e31` |
| Perp SR proxy / implementation | `0x4be28E7597A928835245a10E9161E0c44687b70b` / `0x96fc14b136300f9136c0d589ed7a787b66571574` |
| Perp SR implementation codehash | `0x1d57fb7d55c334bb60b1a6cf666790a5e3e95d24ea6044a1a70a5e5762ce1a53` |
| PairRouter / codehash | `0x97c521D21468022E205d8A57b2fcaeE33d6714d6` / `0x487610478a620be27092ff42bf2dea6bfc08275af635abdc27245329f9801218` |

## 1. Controller Oracle failure priority — closed

The target-only probe `test/ControllerOraclePriorityProbe.t.sol` establishes this exact
`rebalance()` order when the price feed reverts:

```text
SystemOpsPaused → OutOfRebalanceWindow → LastRebalanceTooRecent → Oracle failure
```

The local implementation previously cached the Oracle before window/cooldown validation and was
not compatible in the active-cooldown case. Moving the cache call after those two time guards is
the only production change. The target/local matrix now matches **15/15** with no tolerance:

| Vector | Target | Local |
|---|---|---|
| positive flash mint/redeem, mint2/redeem2 | Oracle `0x0c768c1d` | exact match |
| rebalance during cooldown | `LastRebalanceTooRecent()` `0xa3b3f090` | exact match |
| rebalance at cooldown boundary | Oracle `0x0c768c1d` | exact match |
| rebalance at short-window end | `OutOfRebalanceWindow()` `0xb4675acc` | exact match |
| upkeep / rollover | Oracle `0x0c768c1d` | exact match |
| zero flashMint2 / mint2 | `OpDisabled()` `0x312f6ffa` | exact match |
| user-paused flash mint | `UserOpsPaused()` `0xb3d197c4` | exact match |
| system-paused rebalance/upkeep/rollover | `SystemOpsPaused()` `0x237af6f0` | exact match |

## 2. Two simultaneously mature recover rows — closed

At the same fixed fork, the three SR reserve rows matured at `1,795,114,800`, `1,795,719,600` and
`1,796,324,400`. Warping to the middle timestamp makes exactly the first two recoverable.
One target `recover()` call:

- returned `true`;
- removed both mature rows and retained the sole immature row at index zero;
- increased SR cbBTC by exactly `87,214,028` sat;
- emitted senior/junior `ReserveSynced` pairs for all three original rows in original array order;
- emitted one final cbBTC `ReserveSynced(…, 87,214,028)` event, seven sync events total.

This proved a local event-order difference: the old clean-room code emitted cbBTC once per mature
row. `PerpToken.recover()` now suppresses per-row underlying syncs and emits one final underlying
sync after the loop. `test/PerpTokenReserveCleanup.t.sol` passes **9/9**, including the new exact
two-row event and swap-pop regression.

## 3. PairRouter natural nonzero recipient — still UNKNOWN

The bounded evidence archive contains two natural successful top-level deposit calls with selector
`0x0176cb45`. `script/check_pair_router_recipient_vectors.py` re-read both transactions and receipts
from a public Base RPC and decoded the fourth ABI word:

| Transaction | Block / index | Natural recipient |
|---|---:|---|
| `0xb9a6c480839f914adaadc8c879abb0198fad386a7ef54768cecfc8ca9c21925c` | `52,391,821 / 97` | zero address |
| `0x9332e8818524e3e791f77877df8e1bfca3017483af3aaeaf017ca12c641456f7` | `52,951,098 / 93` | zero address |

Therefore no natural nonzero-recipient vector is available in the bounded evidence. The existing
mutated call fails earlier on payer allowance and does not prove settlement ownership. The correct
conclusion remains **UNKNOWN**, not “unsupported” and not “recipient equals payer”. No production
recipient behavior was changed.

## Verification

```sh
BASE_RPC_URL=https://mainnet.base.org forge test --match-path test/ControllerOraclePriorityProbe.t.sol -vv
BASE_RPC_URL=https://mainnet.base.org forge test --match-path test/PerpTokenDoubleRecoverTargetProbe.t.sol -vv
BASE_RPC_URL=https://mainnet.base.org forge test --match-path test/differential/ControllerDiff.t.sol \
  --match-test testSourceReviewOracleFailurePriorityMatchesTarget -vv
forge test --match-path test/PerpTokenReserveCleanup.t.sol -vv
python3 -B script/check_pair_router_recipient_vectors.py --rpc-url https://mainnet.base.org
```

Current focused results: target Oracle probe `1/1`, target double-recover probe `1/1`, Oracle
differential `15/15` cases in one test, local Perp cleanup `9/9`. Controller runtime is `22,461`
bytes under the `22,500` project ceiling; frozen Controller storage layout remains `84/84`.

The final offline regression completed with **334 passed, 0 failed and 43 RPC-dependent tests
skipped** because `BASE_RPC_URL` was intentionally unset. The RPC-dependent Controller differential
was run separately against the pinned public Base state and passed **10/10**. `UsdVault` and
`UnderlyingPerpVault` storage-layout guards passed, the frozen `UnderlyingPerpVault` ABI matched all
83 entries (`sha256 c7eae5c0efe22100ea12ddf1c3148655548bdc8ba20c5bca30a02dba09362aea`), and
`forge fmt --check`, JSON validation and `git diff --check` passed.
