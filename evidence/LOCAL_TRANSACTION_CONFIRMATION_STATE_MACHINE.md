# Local transaction confirmation state machine

## Classification and boundary

This is `LOCAL-CLEANROOM/BNB-DESIGN` evidence for the independently implemented production
frontend. It does not claim that the target 2Factor frontend uses the same journal, confirmation
depth, replacement detection or recovery UX. Public target observations still stop before wallet
signature and broadcast, so all target post-signature behavior remains `UNKNOWN`.

The regression uses only a synthetic browser wallet and loopback Anvil. No real wallet, private
key, external signature or public-chain broadcast is used.

## Durable record

The browser journal is namespaced by chain ID and account and stores at most 64 records. Each record
is schema-versioned and bound to:

- chain ID and sender;
- transaction hash and nonce, when the RPC exposes it;
- target address;
- calldata selector and byte length;
- transaction value;
- approval/protocol step type and approval index;
- receipt block number, block hash and status.

Malformed JSON, wrong chain/account bindings, invalid addresses/hashes/selectors and oversized
journals are rejected. Journal data is observation-only: it is never used to sign, resubmit or alter
a transaction.

## State machine

| State | Meaning |
|---|---|
| `SUBMITTED` | Wallet returned a hash, but the RPC has not yet exposed the transaction or receipt. |
| `PENDING` | The transaction is visible, or a canonical receipt has fewer than the required confirmations. |
| `CONFIRMED` | A successful receipt is in the canonical block and has the required confirmation depth. |
| `REVERTED` | A failed receipt is canonical and has the required confirmation depth. |
| `REPLACED` | The original hash and receipt are absent while the confirmed account nonce has advanced. |
| `REORGED` | A previously observed receipt disappeared or its block hash is no longer canonical. |
| `RPC_UNAVAILABLE` | Observation failed; the previous stable state is retained as `resumeStatus`. |

The default success threshold is two confirmations. Confirmed/reverted records continue to be
checked until twelve confirmations, allowing a shallow reorg to move them to `REORGED`. A page
reload restores the bounded journal and resumes polling. Portfolio and runtime refresh only after a
record first transitions to `CONFIRMED`; a transaction hash alone never triggers a success refresh.

## Verification

`frontend/tests/transaction-journal.mjs` covers journal schema, binding, idempotent upsert, corrupt
JSON and unavailable storage. `frontend/tests/transactions.mjs` covers pending, confirmed, reverted,
replaced, reorged, RPC-unavailable recovery and wrong-chain rejection.

The real-browser regression freezes two confirmed records (approval plus protocol transaction),
reloads the page and verifies that the confirmation state is recovered from local storage. The
loopback Anvil report in `frontend/fixtures/local-transaction-journal-regression.json` records an
unlocked local transaction transitioning `PENDING -> CONFIRMED -> REORGED` after snapshot rollback;
the snapshot is restored and no public transaction is sent.
