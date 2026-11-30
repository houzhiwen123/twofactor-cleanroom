# Target/local natural-holder action differential

## Scope

This comparison is limited to the five public natural-holder flows frozen in
`frontend/fixtures/target-natural-action-flows.json`. The target observation used public addresses,
a read-only provider with no private key, and a provider policy that rejected every signature and
transaction request. The local side uses only synthetic clean-room addresses and the local wallet
regression; it never sends to a target contract.

Classification:

- target: `TARGET-CONFIRMED/PUBLIC-LIVE/NATURAL-HOLDER/READ-ONLY/PRE-SIGNATURE`;
- local: `SYNTHETIC-LOCAL/PRODUCTION-UI`;
- target behavior after the blocked wallet request: `UNKNOWN`.

## Result

| Flow | Target pre-signature request | Local implementation | Result |
|---|---|---|---|
| Fixed-term tranche redeem | target selector `0x43027cbf` | no complete local Bond inventory or target-compatible batch-redeem ABI | **GAP** |
| Junior Keeper withdraw | Vault `redeem`, selector `0xdb006a75`, no prior approval | proportional local JR Vault redeem, no prior approval | **MATCH** |
| Senior Keeper withdraw | USD Vault `redeem`, selector `0xdb006a75`, no prior approval | proportional local USD Vault redeem, no prior approval | **MATCH** |
| Junior Perp redeem | Perp approval, selector `0x095ea7b3` | Perp approval followed by local Controller `flashRedeem2` plan | **MATCH through approval** |
| Senior Perp redeem | Perp approval, selector `0x095ea7b3` | Perp approval followed by local Controller `flashRedeem2` plan | **MATCH through approval** |

Summary: **4/5 pre-signature flows match; 1/5 is an explicit implementation gap.** All five target
post-signature outcomes remain unknown. In particular, the target Perp probe was stopped at the
approval request, so the local Controller selector after approval is not claimed as target-confirmed
frontend behavior even though the local protocol plan is executable.

The machine-readable comparison is
`frontend/fixtures/target-local-natural-action-differential.json`. It is regenerated and validated by:

```sh
cd frontend
npm run natural-action-diff
node tests/natural-action-differential.mjs
```

## Local browser coverage

The production-wallet regression now exercises the following without a public RPC or real wallet:

- Junior Keeper Max review: `0.000474271839185754` notes to `0 cbBTC + 39.928789 cbBTC-Jr`;
- Senior Keeper Max review: `10.672408` notes to `4.376288 USDC + 6.306321 cbBTC-Sr`;
- Senior Perp Max review: `80.796985` Perp SR with explicit total/protocol/flash fee rows and minimum
  cbBTC output;
- percentage controls for direct redemption and proportional Keeper redemption;
- zero wallet submissions before the explicit confirmation action.

These are synthetic local regression vectors. They prove the local UI and calldata planner are
internally consistent; they do not turn the synthetic balances into target history.

## Remaining closure condition

Fixed-term redemption can only be marked matched after the local application has both:

1. an authoritative local Bond/tranche inventory with claimable balances; and
2. an evidence-backed mapping from the observed target selector `0x43027cbf` to a local ABI and
   parameter layout.

Until then, the Portfolio must not expose a fake fixed-term transaction control or reuse the local
`redeemMature(bytes32,bool,uint256)` selector as if it were the observed target batch call.
