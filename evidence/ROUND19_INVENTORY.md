# Round 19 — Inventory black-box probes

Step 1 of `INVENTORY_SPEC.md`. Probes use public Base state through
`https://mainnet.base.org`; they do not read target source, broadcast transactions, or use keys.
The probe harness is `evidence/round19-probes/Round19InventoryProbe.t.sol`.

Reproduction:

```sh
BASE_RPC_URL=https://mainnet.base.org \
FOUNDRY_TEST=evidence/round19-probes \
forge test --match-path Round19InventoryProbe.t.sol --threads 1 -vv
```

Raw outputs are in:

- `evidence/round19-probes/round19_inventory_probe.log` — first run; its signature test had a
  probe-only GPv2 type-hash mismatch and is not evidence for that test.
- `evidence/round19-probes/round19_signature_probe.log` — corrected EIP-712 signature probes.
- `evidence/round19-probes/round19_getTradeable_probe.log` — full `getTradeableOrder` matrix.
- `evidence/round19-probes/round19_acceptance_bisect.log` — acceptance boundary bisections.
- `evidence/round19-probes/round19_vault_state.log` — public Vault deviation, session, and capacity
  getters used to contextualize the acceptance results.

All five current probe methods passed across the scoped runs: input boundaries, bisection,
`getTradeableOrder`, signature mutations, and `settleToVault`. The first four-method run had three
passes and the probe-only type-hash failure described below; the corrected signature and expanded
order-input tests then each passed. The only later code edit was formatting.

The corrected signature test uses the published CoW GPv2Order type hash (`kind` and token-balance
markers are EIP-712 `string` fields) and verifies the reconstructed digest equals the historical
Settlement hash. The first-run hash mismatch was in the probe's type string, not the target.

## 1. Vault `isAcceptable((address,address,uint256,uint256))`

The target selector is `0x4ef8e2d2`. Arguments below are
`(tokenIn, tokenOut, tokenInAmt, tokenOutAmt)`. A successful call returns ABI `true` or `false`;
the wrong-token example reverts with `UnrecognizedAsset()` (`0x14bc2cd9`).

| State | Probe and target result |
|---|---|
| Redeem tx pre-state, block `53,480,533` | `(USDC, cbBTC, 731,851,567, 955,487)` → true. Holding output fixed, the minimum accepted input is exactly `731,851,567`; holding input fixed, maximum accepted output is exactly `955,487`. |
| Mint tx pre-state, block `53,491,334` | `(cbBTC, USDC, 4,316,589, 3,390,111,185)` → true. Holding output fixed, minimum accepted input is exactly `4,316,589`; holding input fixed, maximum accepted output is exactly `3,390,111,185`. |
| Zero and token-order checks | For both pre-states, input `0` with the observed output → false; output `0` with the observed input → true; swapping token order and the two amounts → true; replacing a pair token with `address(0)` → `UnrecognizedAsset()`. |
| Transaction-block exact values | The redeem pair remains true at block `53,480,534`; the mint pair remains true at block `53,491,335`. |
| Pinned block `54,990,962` | Redeem pair → true; mint pair → false. At this block the Vault reports `rebalanceCapacity.maxRebalanceUnderlying = 0`. |

Public state from `round19_vault_state.log`: `maxUnderlyingDeviationPerc = 5e16` and
`maxUsdDeviationPerc = 5e15` in all three sampled states. `rebalanceCapacity` reports:

| Block | Max underlying | Underlying price | `isMintingPerp` | `sessionCapacity.active` |
|---:|---:|---:|---|---|
| 53,480,533 | 960,289 | 77,368.29571666 USD/BTC | false | false |
| 53,491,334 | 4,316,589 | 77,759.21517277 USD/BTC | true | false |
| 54,990,962 | 0 | 74,829.40645796 USD/BTC | false | false |

**Inference, limited to these inputs:** both amount boundaries are consistent with a quote/price
predicate, but the exact formula was not identified. The observed predicate is not a reliable
preflight for local `UsdVault.swap`: it returns true for zero output and for the reverse token order,
and the pinned redeem quote is true while reported rebalance capacity is zero. Those cases would
not establish that a swap succeeds in the current session. Do not infer capacity, active-direction,
or minimum-size checks from `isAcceptable` alone.

Local `IUsdVault` currently has no `isAcceptable`. `UsdVault.swap(address,address,uint256,uint256)`
first checks swapper authorization, supported token pair, and the active session direction. Its
mint/redeem path also checks underlying-price deviation and `_validateActualRebalance` capacity and
minimum operation size (`src/vault/UsdVault.sol:472-524,628-646`). In particular, zero output passes
the observed target `isAcceptable` probe but cannot satisfy the local nonzero minimum operation
value. The new target results therefore contradict the spec's assumption that `isAcceptable` is
equivalent to “the same `swap` would succeed.”

## 2. `isValidSignature(bytes32,bytes)`

The exact order from `trace_900073_drpc.txt:662-665` was called from Settlement at the pre-state
block `61,362,193` and at transaction-block state `61,362,194`. Its order hash is
`0x652ec8f5cd7ddd19efa0930b341f69c28879c39ea7a0d8336026876c9b1765d1`; order fields are sell
cbBTC `1,263,704`, buy USDC `762,896,373`, receiver Inventory, `validTo = 0x6b0497c0` (pre-state
timestamp + 290 seconds), zero fee, SELL, not partially fillable, and ERC-20 balance modes.

Both exact calls return EIP-1271 magic `0x1626ba7e`. Inventory's cbBTC and USDC balances at the
pre-state block were both zero. Further local `deal` probes setting the sell-token balance to zero,
below the sell amount, or exactly the sell amount, and the buy-token balance to zero or exactly the
buy amount all return the same magic value.

Each order-field variation below was re-hashed with the public CoW GPv2 EIP-712 type hash and
Settlement domain, so the result is not simply a stale-hash failure:

| One-field mutation | Target result |
|---|---|
| Hash only | `InvalidOrder("hash")` |
| Receiver | `InvalidOrder("receiver")` |
| `validTo = now - 1` | `InvalidOrder("expired")` |
| `validTo = now`, `now + 1,800`, `now + 1,801` | EIP-1271 magic for all three |
| Nonzero fee | `InvalidOrder("fee")` |
| Kind BUY | `InvalidOrder("kind")` |
| Partially fillable | `InvalidOrder("partial")` |
| Sell or buy token balance mode set to INTERNAL | `InvalidOrder("balance")` |
| Changed `appData` | EIP-1271 magic |
| Sell amount + 1 | `InvalidOrder("price")` |
| Buy amount + 1 | EIP-1271 magic |
| Token pair and amounts swapped | `InvalidOrder("kind")` |

All `InvalidOrder` results use selector `0x0a329394`; raw revert payloads are in
`round19_signature_probe.log`. Direct pre-state and transaction-block calls succeed without
replaying a loan or settlement transaction; this order did not require an in-flight loan in these
read-only calls.

**Spec conflict for Step 2:** the evidence contradicts a mandatory ERC-20-balance requirement and
the stated strict `validTo <= block.timestamp + 1,800` rule: zero balances pass, and `now + 1,801`
passes. The maximum accepted future `validTo` was not searched beyond +1,801, so its upper bound is
still unknown. `appData` and buy amount also are not constrained to the historical values in these
probes.

## 3. `getTradeableOrder`

The probe varied `staticInput` over empty bytes, `abi.encode(false/true)`,
`abi.encode(uint8(0/1))`, `abi.encode(SALT_USD_IN)`, and encoded USDC/cbBTC addresses, with
`ctx = 0`, `SALT_USD_IN`, or `SALT_UNDERLYING_IN` and empty `offchainInput`.

| Pre-state | First successful input and result |
|---|---|
| Redeem, block `53,480,533` | `staticInput = abi.encode(USDC)` succeeds for each tested `ctx`. Returns SELL: sell cbBTC `955,487`, buy USDC `731,851,567`, receiver Inventory, fee zero, not partially fillable, ERC-20 balances. |
| Mint, block `53,491,334` | `staticInput = abi.encode(cbBTC)` succeeds for each tested `ctx`. Returns BUY: sell USDC `3,390,111,185`, buy cbBTC `4,316,589`, receiver Inventory, fee zero, not partially fillable, ERC-20 balances. |
| Pinned, block `54,990,962` | Both encoded token addresses revert `InvalidOrder("no capacity")`. |

The bool and uint8 variants generally revert `InvalidOrder("direction")`; encoding the bytes32 salt
as `staticInput` empty-reverts. Both salts as `ctx` produced the same successful orders as zero
context for the two pre-states above. These are observed examples, not a complete rule for
`verify`/`getTradeableOrder`.

## 4. `settleToVault(address)`

The argument behaves as a token to sweep, not a recipient. In a pinned-block local fork,
`0xBEEF` called it with balances set independently to zero, 1,000 USDC (`1,000e6`), 1,000 cbBTC
raw units, or both. Each case was isolated with a state snapshot.

| Inventory balance | Argument | Result |
|---|---|---|
| Neither | Vault, USDC, cbBTC | Empty success, no events |
| USDC only | USDC | Transfers all `1,000,000,000` USDC from Inventory to Vault; Inventory USDC becomes zero |
| cbBTC only | cbBTC | Transfers all `1,000` cbBTC raw units from Inventory to Vault; Inventory cbBTC becomes zero |
| Both | USDC / cbBTC | Transfers only the named token to Vault; the other token remains in Inventory |
| Any tested balance case | Vault | Empty success, no events |
| Any tested balance case | Morpho | Empty revert, no events |
| Zero balances | `address(0)` | Reverts in the local probe; public `cast call` at the pinned block also reported EVM revert, without decoded revert bytes. Balanceful local calls to zero additionally hit Foundry's missing-persistent-address diagnostic, so those particular revert bytes are harness artifacts. |

The raw ERC-20 `Transfer` logs and balance deltas are in
`round19_inventory_probe.log`. No historical active-flow call to this selector was replayed in
this step. Prior caller-matrix evidence found `settleToVault(Vault)` empty-success for all tested
senders (`/home/ubuntu/notes/INVENTORY_RECON2.md:117`); the new probes explain that result as a
non-token argument/no-op, not evidence that the argument is a destination.

## 5. Remaining unknowns

Per the spec, `provideInventory`, `flashLoanAndCallBack`, and `onMorphoFlashLoan` were not subjected
to a new etch-replay in Step 1. Existing caller/state evidence is summarized in
`/home/ubuntu/notes/INVENTORY_RECON2.md:108-120`; loan-flow invariants beyond those probes remain
**UNKNOWN** until the replay harness.

Before Step 2, resolve the behavior conflicts above: should implementation follow the target
observations (including balance-independent signature acceptance, +1,801 `validTo`, and a
price-oriented `isAcceptable` distinct from swap success), or the stricter requirements written in
`INVENTORY_SPEC.md`? No production source was changed in Step 1.
