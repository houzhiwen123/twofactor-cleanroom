# Differential harness v1

## Scope and reproduction

The harness compares public target calls at Base block `54,990,962` with local
implementations. It reads no verified source, sends no transactions to Base, and never changes
`src/` in response to a mismatch. Planner/policy comparisons are exact success/revert and
return-data byte comparisons. Controller comparisons additionally include user token deltas,
perp supply deltas, full post-operation reserve data, Controller fee balances, and normalized
event sequence.

Run from the repository root with Foundry v1.9.0 and the default profile:

```sh
export PATH="$HOME/.foundry/bin:$PATH"
export BASE_RPC_URL=https://mainnet.base.org
export DIFF_FUZZ_RUNS=256
forge test --match-path 'test/differential/*Diff.t.sol' --fuzz-runs "$DIFF_FUZZ_RUNS" --threads 1 -vv
```

If `BASE_RPC_URL` is unset, each differential test skips using `vm.envOr`; the harness does not
require a fork for ordinary offline tests. To check that behavior:

```sh
env -u BASE_RPC_URL forge test --offline --match-path 'test/differential/*Diff.t.sol' --threads 1
```

Fork constants:

| Target | Address |
|---|---|
| PerpBalancer | `0x30333a6B8744a1203D060E108dDC8C155059aCbf` |
| FeePolicy | `0x1E3DbDc2aDF4d5fDd1efDFB9FF05e4154D0c00E8` |
| Controller | `0x682F3a053B0260daD4EbEee3924B1618B330A200` |

## Comparison coverage

Layer A fuzzes `computeSystemRebalancePlan`, `computePerpSrRolloverState`,
`computePerpJrLiquidity`, `computeRolloverPolicy`, `computeBackupRolloverPolicy`,
`computePerpSrRolloverPlan`, FeePolicy `computeOpFees`, and `computeRebalanceVal`.
Planner inputs contain one to four SR rows and zero to four JR rows, with maturities spanning
`0..3,000,000` seconds (including `604,800`), balances and values in `0..1e15`, ratios in
`1e15..1e18`, the default `5e17` tranche ratio, and either the target manager or an alternate
manager. Paired JR rows use matching bond IDs, supply, and claims. Deterministic vectors cover
Round 14 backup execution and the matching Round 18 backup, rollover-state, and system-rebalance
observations.

The sole v1 allowlist gap is `UNPAIRED_STALE_ROWS`, evidenced by
`evidence/ROUND18_STALE_ORDER.md`. It applies only when a stale senior row has no non-senior JR
row with that bond ID. `computeRolloverPolicy` does not include the JR reserve in its ABI, so the
harness carries the exact predicate result from the same generated SR/JR input pair and also
requires a nonzero decoded unpaired stale amount. No other policy or planner mismatch is
allowlisted. Every allowed mismatch emits `DIFF_ALLOWED UNPAIRED_STALE_ROWS <calldata hex>`.
Non-allowlisted mismatches write `out/diff/<case>-<n>.json` and fail with the minimal failing
calldata in the assertion message.

Layer B mirrors target Controller reserve balances and tranche registration order into local
PerpTokens, uses the target BondsManager/oracle, configures local FeePolicy from target getters,
copies Controller configuration and relevant fee balances, and matches perp supply. It compares
`flashMint2` SR-only/JR-only/both, `flashRedeem2` SR-only/JR-only/both, `mint2` with the latest
tranche pair, `redeem2`, rebalance in-window, the value-cap boundary, and paused-operation
revert selectors. `systemReserveState()` is byte-checked before every operation. Upkeep, public
rollover, and issuer flows are out of scope for v1.

FeePolicy's shared public getters are configured and compared as encoded bytes: `owner`,
`pendingOwner`, both fee structs, both debasement structs, both AUM percentages,
`protocolMaxOpFeePerc`, and `protocolFeeCollector`. The local implementation exposes no
additional public configuration getter absent from the target interface used here.

## Results

Fork command: `BASE_RPC_URL=https://mainnet.base.org DIFF_FUZZ_RUNS=256 forge test
--match-path 'test/differential/*.t.sol' --fuzz-runs 256 --threads 1 -vv`. The three Layer A
fuzz tests that completed without a counterexample ran 256 inputs each. Foundry stops a fuzz test
at the first non-allowlisted counterexample, then shrinks it; the reported `runs: 0` is the
shrunk counterexample, not a count of successful inputs before it. Accordingly, match counts for
those failed fuzz tests are unavailable and are not represented as zero.

| Function or case | Match | Mismatch | Allowlisted |
|---|---:|---:|---:|
| `computeSystemRebalancePlan` | 256 | 0 | 0 |
| `computePerpSrRolloverState` | 256 | 0 | 0 |
| `computePerpJrLiquidity` | unavailable (stopped at first counterexample) | 1 | 0 |
| `computeRolloverPolicy` | unavailable (stopped at first counterexample) | 1 | 0 |
| `computeBackupRolloverPolicy` | unavailable (stopped at first counterexample) | 1 | 0 |
| `computePerpSrRolloverPlan` | unavailable (stopped at first counterexample) | 1 | 2 |
| FeePolicy `computeOpFees` | unavailable (stopped at first counterexample) | 1 | 0 |
| FeePolicy `computeRebalanceVal` | 256 | 0 | 0 |
| Controller operation matrix | unavailable (stopped at first counterexample) | 1 | 0 |
| Round 14/18 matching deterministic vectors | 4 | 0 | 0 |
| Round 18 unpaired stale-row vector | 0 | 0 | 2 |

Layer A ran 11 Planner tests (7 passed, 4 failed) and 2 FeePolicy tests (1 passed, 1 failed).
The initial combined fork command therefore reported 8 passed, 6 failed, 0 skipped of 14 tests;
its Controller test first failed during mirror setup. The mirror was corrected to derive tranche
order from target `reserveData()` and to copy the packed `lastRebalanceTimestampSec` field without
overwriting neighboring packed configuration. A subsequent 256-run Controller-only fork command
completed setup and found the event mismatch below in the first operation. The Controller
operation matrix did not proceed beyond that counterexample.

The sole allowlist was exercised twice by the Round 18 stale-row deterministic case; both
comparisons were logged as `DIFF_ALLOWED UNPAIRED_STALE_ROWS`. The allowed case is not counted
as a match. No fuzz counterexample was allowlisted in the observed output.

### Non-allowlisted mismatches

The exact generated function calldata and full target/local return bytes are captured in the
named `out/diff/*.json` artifacts when the fork command runs. The minimized Foundry test inputs
and observed differences are:

| Case | Minimized test input / calldata | Target vs local |
|---|---|---|
| `computeBackupRolloverPolicy` | seed `0x…3f1c`; `out/diff/computeBackupRolloverPolicy-1.json` | Target reverts with Panic `0x32` (array out of bounds); local succeeds (320 return bytes). |
| `computePerpJrLiquidity` | seed `0x…14e1`; `out/diff/computePerpJrLiquidity-1.json` | Both succeed. Returns differ: target `(8080452074728, 991228506549426, [225516478440346])`; local `(8080452074728, 1066513885652808, [0])`. |
| `computePerpSrRolloverPlan` | seed `0xca0b7d0ea6c79007baa688decba0576a6f7067b5085d7fb0c3df627e3242895f`; `out/diff/computePerpSrRolloverPlan-1.json` | Both succeed; encoded returns are 704 bytes (target) vs 448 bytes (local). |
| `computeRolloverPolicy` | seed `0x…3f1c`; `out/diff/computeRolloverPolicy-1.json` | Target reverts with Panic `0x12` (division by zero); local succeeds (352 return bytes). |
| FeePolicy `computeOpFees` | `(false, false, 4, 5832391729492099823, 453, 1989)`; `out/diff/computeOpFees-1.json` | Both succeed, protocol fee is 0; target total fee `29945044050910280`, local `29945044050910279` (one-unit difference). |
| Controller `flashMint2_sr` | `(300, 0, 0, 0)`; calldata is `0x00a9fae0` followed by those ABI words; `out/diff/controller_flashMint2_sr-1.json` | Call return bytes, user deltas, supply deltas, post-reserves, and fee balances match. Normalized event-sequence hashes differ: target `e0bf4fc439c16a8c762596e96da8db6fb91910ea3d6fda604a9d476399ff6676`, local `27af81d9a578221b5b131bac331ac4a1fe041b4c4b0c9610717a204a2d808171`. |

For planner mismatches, the artifact contains the full nested target calldata; the short seed above
is the minimized `testFuzz_*` argument used by the harness generator. These generated artifacts
are under Foundry's ignored `out/` directory and are regenerated by the documented command.

Offline skip: with `BASE_RPC_URL` unset, the differential suites compiled and reported 14 skipped,
0 passed, 0 failed. The Controller-only offline check after the reserve-seeding correction also
reported 1 skipped, 0 passed, 0 failed.

Full offline suite: the first `forge test --offline --threads 1` attempt was killed by
`solc exited with signal: 9 (SIGKILL)`. An 8 GiB swapfile was then enabled and the retry compiled
successfully. It ran 44 suites: 328 passed, 1 failed, and 14 skipped (343 total). The failure was
`test/GenesisDeployment.t.sol:GenesisDeploymentTest.testExitSafetySingleSideSrFivePercentFeeCeilingSurvey`,
which reverted with `EvmError: OutOfGas` at 1,073,720,760 gas. All 14 differential tests skipped
without an RPC URL. This failure is in an unchanged existing test, not in the differential
directories; it was not modified to suppress the failure. Running that exact test alone reproduced
the same OutOfGas failure and gas figure.
