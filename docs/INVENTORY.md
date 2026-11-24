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
- **UNKNOWN:** `isAcceptable`'s precise rounding/discount implementation is not publicly exposed.
  The best-fit one-sided 1% quote margin matches 8 of 12 bisection boundaries; the four one-unit
  differences are listed in `evidence/ROUND19_INVENTORY.md`.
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

The remaining mismatch is a real output difference in the replay; the harness has not established
which Inventory behavior caused the external order's fill amount to change, so that mechanism is
**UNKNOWN**. The target `getTradeableOrder` at block 53,481,733 returns the same redeem order as
the local formula for the observed Vault capacity (`sellAmount=1,091,850`, `buyAmount=831,001,976`),
so that getter alone does not explain the transfer difference. Balance-vector index 8 is
Settlement USDC (accounts are Inventory, Vault, Settlement, Morpho, Controller, SR, JR; token
order is USD/underlying/SR/JR). The fork test emits the first differing normalized event and
balance delta, then fails after collecting all five cases. Foundry's `vm.transact(bytes32)` has no
return value for the underlying EVM transaction status or revert payload; the harness can compare
whether the cheatcode invocation itself succeeded, but the local transaction status remains
**UNKNOWN**. Logs and balance deltas are still compared for every case.

## Verification snapshot

- Inventory and `isAcceptable` unit tests: 10 passed.
- Offline suite: 338 passed, 1 failed, 23 skipped. The single failure is the pre-existing
  `GenesisDeploymentTest.testExitSafetySingleSideSrFivePercentFeeCeilingSurvey` OutOfGas at
  1,073,720,760 gas.
- Runtime-size guard: passed; Inventory 7,999 bytes, UsdVault 18,845 bytes, PerpController 21,530
  bytes.
- UsdVault storage-layout guard: passed; expected slots/offsets preserved.
