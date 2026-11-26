# PairRouter deposit compatibility closure

## Scope

This report corrects three Phase 1 claims using only public Base state in a local Foundry fork and
one explicitly labelled local deployment of the public target USD Vault implementation. No wallet,
private key, signature, broadcast, target `deal`/`store`, or target source was used.

| Item | Locked reference |
|---|---|
| Chain | Base (`8453`) |
| Natural transaction / pre-state | `0x9332e8818524e3e791f77877df8e1bfca3017483af3aaeaf017ca12c641456f7` |
| Block / transaction index | `52,951,098 / 93` |
| Additional archived natural deposit | `0xb9a6c480839f914adaadc8c879abb0198fad386a7ef54768cecfc8ca9c21925c` at `52,391,821 / 97` |
| PairRouter | `0x97c521D21468022E205d8A57b2fcaeE33d6714d6` |
| USD Vault proxy | `0xe356D1Ed9AD82cCc79E70F50aBCE08057e8d75F3` |
| USD Vault public implementation used in synthetic probe | `0xF85EE52a320F2B8CF4E670cd40D8218519FDaACF` |
| Reproducible probe | `evidence/probe-tests/PairRouterDepositClosureProbe.t.sol` |

## Results

| Question | Result | Evidence class | Clean-room action |
|---|---|---|---|
| `minUsdFromTrade` | `0` succeeds. Every bounded positive value tested (`1`, `5`, `6`, `3,671`, `3,672`, `4,059`, `4,060`, `type(uint256).max`) reverts before tracked asset movement with `InvalidParamDefn()` (`0xd126d255`). The same holds when `underlyingToTrade` is `0`, `1`, or `6`, so it is not a trade-output comparison. | TARGET-CONFIRMED, bounded to this natural vector | `PairRouter` rejects a nonzero field with `InvalidParamDefn()` before pulling user assets. It is not treated as a trade slippage floor. |
| PairRouter health priority | With mocked `isHealthy()=false`, `healthCheck=true` reverts with `0xc9f488c6`; `false` passes the Router boundary but later reverts with `OpUnavailable("strategy")` (`0xf0b62b3b`). Both failures are atomic. | TARGET-CONFIRMED target-fork behavior | Preserve Router-level flag semantics; do not interpret it as disabling the Vault’s own guard. |
| Direct USD Vault health | A fresh local proxy of the public target implementation with local mock dependencies rejects both zero and positive `deposit` calls with `OpUnavailable("strategy")` when its strategy is unhealthy. | SYNTHETIC-FORK / target implementation behavior | `UsdVault.deposit` now performs the same configured-strategy guard before quote/token movement in the production `initExecution` path. |
| Explicit recipient | The two archived natural successful deposits both have the fourth ABI word (`recipient`) equal to `address(0)`. Changing the later vector to a nonzero recipient fails with `Error("ERC20: transfer amount exceeds allowance")` before settlement, so it cannot establish recipient semantics. | UNKNOWN after bounded archive/public-RPC verification | No recipient-specific target claim is added. A natural transaction hash with original nonzero recipient and valid allowance is required. |

## Corrected boundary

`script/check_pair_router_recipient_vectors.py` re-reads both transactions and receipts from a
public Base RPC, validates successful top-level calls to selector `0x0176cb45`, and decodes the
recipient word. It reports `2` successful natural vectors and `0` nonzero recipients. This closes
the bounded search honestly as `UNKNOWN`; it does not prove nonzero recipients never occurred.

The old assertions that a positive `minUsdFromTrade` exactly equal to a sampled DEX result should
succeed, that `healthCheck=false` disables all health checks, and that a mutated recipient proves
explicit-recipient settlement were all invalid. They have been replaced by target-fork regressions
or marked unknown.

## Verification commands

```sh
FOUNDRY_TEST=evidence/probe-tests BASE_RPC_URL=https://mainnet.base.org \
  forge test --match-path evidence/probe-tests/PairRouterDepositClosureProbe.t.sol -vv

forge test --match-path test/PairRouter.t.sol -vv
forge test --match-path test/UsdVaultDepositHealth.t.sol -vv
```

The first command is read-only public-chain fork evidence; the latter two are local-cleanroom
regressions.
