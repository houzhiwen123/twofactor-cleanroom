# Inventory

`Inventory` is a direct, constructor-configured contract. It has no proxy, owner, or role system.
It holds standing approvals for USD and underlying to the USD Vault and CoW relayer. Loan state is
stored transiently so it does not alter persistent storage.

## Call flow

1. CoW's flash-loan router calls `flashLoanAndCallBack(lender, asset, amount, data)`.
2. Inventory records the loan transiently and requests a Morpho flash loan.
3. Morpho calls `onMorphoFlashLoan`; Inventory invokes the CoW router callback.
4. The HooksTrampoline calls `provideInventory`, which forwards the observed token pair and
   amounts to `UsdVault.swap`.
5. Inventory approves Morpho for repayment. Once the loan returns, remaining USD and underlying
   balances are swept to the Vault.
6. `settleToVault(token)` permissionlessly sweeps only that token; passing the Vault itself is a
   no-op.

`getTradeableOrder` reads Vault capacity and the underlying oracle price. It accepts
`staticInput = abi.encode(tokenIn)`, emits the observed SELL redeem or BUY mint order, and reverts
`InvalidOrder("no capacity")` when capacity is zero. `isValidSignature` checks the CoW EIP-712
order hash, receiver, expiry, fee, kind/direction, partial-fill and ERC-20 balance-mode markers,
then asks `UsdVault.isAcceptable` to validate the quote. Actual Inventory token balances are not a
signature precondition.

## Evidence status

- **TARGET-CONFIRMED:** Constructor getter surface and Base addresses; ERC-1271 order checks and
  revert reasons in `evidence/ROUND19_INVENTORY.md`; permissionless token sweeps; observed CoW,
  Morpho, HooksTrampoline and Vault call sequence in `/home/ubuntu/notes/INVENTORY_RECON2.md`.
- **TARGET-CONFIRMED:** `validTo < block.timestamp` is expired; `uint32.max` succeeds in the tested
  historical state. No upper bound is implemented.
- **UNKNOWN:** `verify` has no positive behavior confirmed in the public probes; the local method
  reverts `InvalidOrder("direction")`. Unprobed contexts, unusual token behavior, and callback edge
  cases may differ.
- **TARGET-CONFIRMED:** cbBTC→USDC applies the 1% margin after converting the oracle value to raw
  USDC units; this matches all 17 probed boundaries. USDC→cbBTC uses a 1%-discounted oracle price
  and matches 16/17 boundaries.
- **UNKNOWN:** the remaining USDC→cbBTC rounding case at block 53,480,533 and input 731,851,567
  USDC differs by one cbBTC unit (local 955,486; target 955,487). The full 34-point table and
  formula search are in `evidence/ROUND19_INVENTORY.md` and `evidence/round19-probes/`.
- **BNB-DESIGN:** Constructor rejects zero addresses; callback token restrictions and unsupported
  sweep tokens use strict failure behavior where the target has not been fully characterized.

## Deployment and handover

Run `forge script script/DeployInventory.s.sol:DeployInventory --rpc-url <base-rpc> --account <account>`
for a simulation. Add `--broadcast` only when an operator explicitly approves deployment. The
script accepts `INVENTORY_VAULT`, `INVENTORY_USD`, `INVENTORY_UNDERLYING`, `INVENTORY_COW_ROUTER`,
`INVENTORY_SETTLEMENT`, `INVENTORY_LENDER`, `INVENTORY_HOOKS_TRAMPOLINE`,
`INVENTORY_COW_RELAYER`, and `INVENTORY_COMPOSABLE_COW`; Base defaults are provided. It prints the
`updateSwapper(inventory,true)` calldata for governance execution. Do not grant the swapper role
until the deployed bytecode and constructor arguments have been reviewed.

The fork differential tests require `BASE_RPC_URL`; they are skipped when it is unset. No deployment
or broadcast is part of this repository's verification.

## Historical replay result

At the five transaction block-prestates, `vm.transact(txHash)` replayed the original transaction
against target runtime, then against the locally deployed runtime etched at the same Inventory
address. Four cases matched the compared event sequence and token balances. The mint-direction
signature rule was extended to accept BUY only for USD→underlying; after that change both formerly
no-log mint replays matched. One case still differs:

| Transaction | Result | First difference |
|---|---|---|
| `0x9000733b…0120d9c` | Match | — |
| `0xf49ebfa4…17c7568e` | Match | — |
| `0x4adb0572…e5b80276` | Match | — |
| `0x9a9970e7…b6583546` | Match | — |
| `0x377dbd98…a58783dc` | Mismatch | `log[29]` USDC `Transfer` from `0xbb1b…0c99` to Settlement: target `839,528,420`, local `839,864,372`; first aggregate difference is Settlement USDC delta `-132,880` target / `+203,072` local |

The unmodified target replay control for `0x377…` matches the on-chain receipt exactly: status
`0x1`, block `53,481,734`, gas used `1,856,894`, and all 39 logs match emitter, topics, and data
(`target_receipt_control_377_compare.log`). This is not a receipt-replay harness artifact.

Full target/local traces show identical `provideInventory` arguments and Vault swap result,
`isAcceptable(USDC, cbBTC, 831,001,976, 1,091,850) = true`, and identical EIP-1271 signature
inputs/results. The HooksTrampoline call succeeds under its 2,000,000 gas cap on both sides:
target/local `execute` use 1,019,582/1,020,034 gas, and `provideInventory` uses
1,018,214/1,018,666. Its empty return is encoded as `RETURN` on target and `STOP` locally. The
first differing returned quote is from the downstream external staticcall
`0xFFFF…::561fa97d`: identical calldata, 97,603/97,584 gas used, but it returns a different amount;
the subsequent pool-to-Settlement USDC transfer is 839,528,420 target vs 839,864,372 local.
The hook does not revert and no try/catch divergence is visible. The trace cannot establish whether
the small gas delta, an unobserved external-state detail, or another factor causes the external
quote difference; the Inventory mechanism remains **UNKNOWN** and no speculative Inventory change
was made. Raw trace excerpts and full trace are under `evidence/round19-probes/`.

The target `getTradeableOrder` at block 53,481,733 returns the same redeem order as the local
formula for the observed Vault capacity (`sellAmount=1,091,850`, `buyAmount=831,001,976`), so that
getter alone does not explain the transfer difference. Balance-vector index 8 is Settlement USDC
(accounts are Inventory, Vault, Settlement, Morpho, Controller, SR, JR; token order is
USD/underlying/SR/JR). Foundry's `vm.transact(bytes32)` has no return value for the underlying EVM
transaction status or revert payload; local transaction status therefore remains **UNKNOWN**.

## Verification snapshot

- Inventory unit and `isAcceptable` tests: 11 passed. The focused quote test was rerun after a
  local-variable rename and passed 3/3.
- Other tests touching `UsdVault`: 105 passed across 14 test files. The scoped offline set totaled
  116 passed, 0 failed, 0 skipped across 16 suites.
- `InventoryReplayDiff`: four historical transactions match; `0x377dbd98…a58783dc` still differs
  at log 29 as described above. The target receipt-control test passes (39/39 logs).
- Runtime-size guard passed: Inventory 7,999 bytes, UsdVault 18,845 bytes, PerpController 22,242
  bytes. UsdVault storage-layout guard passed.
- `forge fmt --check` for the edited Solidity files and `git diff --check` passed after the final
  formatting adjustment. The full offline suite was not rerun for this quote change.
