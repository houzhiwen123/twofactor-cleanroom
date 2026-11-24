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
allowlisted. Outside survey mode, each allowed mismatch emits
`DIFF_ALLOWED UNPAIRED_STALE_ROWS <calldata hex>`; survey mode aggregates those cases in its
summary count.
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

The deterministic Layer A surveys run with:

```sh
BASE_RPC_URL=https://mainnet.base.org DIFF_SURVEY=1 DIFF_SURVEY_N=256 \
  forge test --match-path 'test/differential/*.t.sol' --match-test 'testSurvey_.*' --threads 1 -vv
```

Each survey uses `keccak256(abi.encode(i))` for `i = 0..255` and the same per-function input
builder as the corresponding fuzz test. It continues through all samples, writes every
non-allowlisted mismatch to `out/diff/`, and logs only the first three seeds in each mismatch
category. Full output is in `evidence/diff_survey_256.log`.

The Controller matrix was run on the fork with one fuzz input so all named operation cases could
complete before the final assertion:

```sh
BASE_RPC_URL=https://mainnet.base.org FOUNDRY_FUZZ_RUNS=1 \
  forge test --match-path test/differential/ControllerDiff.t.sol \
  --match-test testFuzz_ControllerOperations --threads 1 -vv
```

Every operation is recorded before the test fails once with its aggregate mismatch summary.
Each non-allowlisted mismatch is written to `out/diff/controller_*.json`. Event mismatches log
the first differing sequence index and the complete normalized event sequences, including
emitter role, topic0, known event name, topics, and data. The captured matrix log is
`evidence/diff_controller_matrix.log`.

| Function or case | Match | Mismatch | Allowlisted |
|---|---:|---:|---:|
| `computeSystemRebalancePlan` | 256 | 0 | 0 |
| `computePerpSrRolloverState` | 256 | 0 | 0 |
| `computePerpJrLiquidity` | 123 | 127 | 6 |
| `computeRolloverPolicy` | 179 | 47 | 30 |
| `computeBackupRolloverPolicy` | 213 | 43 | 0 |
| `computePerpSrRolloverPlan` | 237 | 13 | 6 |
| FeePolicy `computeOpFees` | 241 | 15 | 0 |
| FeePolicy `computeRebalanceVal` | 256 | 0 | 0 |
| Controller operation matrix | 3 | 10 | 0 |
| Round 14/18 matching deterministic vectors | 4 | 0 | 0 |
| Round 18 unpaired stale-row vector | 0 | 0 | 2 |

Survey mismatch categories:

| Function | target-revert/local-ok | local-revert/target-ok | both-ok-different-return | both-revert-different-data |
|---|---:|---:|---:|---:|
| `computeBackupRolloverPolicy` | 43 | 0 | 0 | 0 |
| `computePerpJrLiquidity` | 0 | 0 | 127 | 0 |
| `computeRolloverPolicy` | 36 | 0 | 11 | 0 |
| `computePerpSrRolloverPlan` | 0 | 0 | 13 | 0 |
| `computeOpFees` | 0 | 0 | 15 | 0 |

All target-revert/local-ok survey cases above returned panic selector `0x4e487b71`. The first
three seeds per category are logged in `evidence/diff_survey_256.log`; the survey JSON artifacts
preserve the full generated calldata and target/local returndata.

Controller operation results for the shrunk fuzz input `(amountSeed, shareSeed) = (300, 3)`:

| Case | Result | First event difference (target/local normalized event counts) | Exact minimal calldata (`diff_controller_matrix.log`) |
|---|---|---|---|
| `flashMint2_sr` | mismatch | index 3 (5 / 5) | `:19` |
| `flashMint2_jr` | mismatch | index 3 (5 / 5) | `:33` |
| `flashMint2_both` | mismatch | index 2 (10 / 10) | `:47` |
| `flashRedeem2_sr` | mismatch | index 10 (14 / 15) | `:71` |
| `flashRedeem2_jr` | mismatch | index 0 (5 / 6) | `:104` |
| `flashRedeem2_both` | match | — | `:120` |
| `redeem2` | mismatch | index 0 (20 / 0) | `:121` |
| `mint2_latest_pair` | mismatch | index 2 (10 / 6) | `:144` |
| `value_cap_at` | mismatch | no event-sequence difference | `:164` |
| `value_cap_over` | mismatch | no event-sequence difference | `:165` |
| `rebalance` | mismatch | index 0 (0 / 4) | `:166` |
| `paused_flashMint2` | match | — | `:174` |
| `paused_rebalance` | match | — | `:175` |

The rebalance comparison seeds both Controller timestamps as due without warping the fork time,
so the oracle remains at the pinned block's current timestamp. The final summary was
`match=3 mismatch=10 allowlisted=0`. The Round 18 allowlist remained narrow: its deterministic
unpaired-stale-row case still counted as 2 allowlisted mismatches, not matches.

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
| Controller `flashMint2_sr` | `flashMint2(301, 0, 0, 0)`; `evidence/diff_controller_matrix.log:19`; `out/diff/controller_flashMint2_sr-1.json` | Normalized event sequences first differ at index 3 (5 events each); the log prints both full sequences. |

For planner mismatches, the artifact contains the full nested target calldata; the short seed above
is the minimized `testFuzz_*` argument used by the harness generator. These generated artifacts
are under Foundry's ignored `out/` directory and are regenerated by the documented command.

Offline skip: `env -u BASE_RPC_URL -u DIFF_SURVEY forge test --offline --match-path
'test/differential/*.t.sol' --threads 1` compiled all differential files and reported 22 skipped,
0 passed, 0 failed. The six Planner surveys and two Policy surveys skip unless
`DIFF_SURVEY=1`; all fork differential cases skip when `BASE_RPC_URL` is unset.

Genesis gas regression check: the exact survey test failed at both base commit `5add072` and the
previous HEAD `8f2795e` with `EvmError: OutOfGas`, gas `1,073,720,760`. Neither root
`foundry.toml` nor the test sets an explicit `gas_limit`. Since the test also fails at base, this
does not establish the oracle-cache change as the cause; per-operation gas deltas were not
measured.

Full offline suite: the first `forge test --offline --threads 1` attempt was killed by
`solc exited with signal: 9 (SIGKILL)`. An 8 GiB swapfile was then enabled and the retry compiled
successfully. It ran 44 suites: 328 passed, 1 failed, and 14 skipped (343 total). The failure was
`test/GenesisDeployment.t.sol:GenesisDeploymentTest.testExitSafetySingleSideSrFivePercentFeeCeilingSurvey`,
which reverted with `EvmError: OutOfGas` at 1,073,720,760 gas. At that time, all 14 pre-survey
differential tests skipped without an RPC URL; the current scoped check above reports 22 skipped.
This failure is in an unchanged existing test, not in the differential
directories; it was not modified to suppress the failure. Running that exact test alone reproduced
the same OutOfGas failure and gas figure.
