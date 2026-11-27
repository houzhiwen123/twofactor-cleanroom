# Mandatory natural-history gaps — bounded closure

## Verdict

Two target-compatibility questions remain **UNKNOWN** after bounded public Base discovery:

1. no natural top-level Controller `mint2` transaction was established; and
2. no natural successful PairRouter deposit with a nonzero recipient was established.

These are evidence-availability limits, not claims that either behavior is impossible. No local
synthetic vector is promoted to natural history, and no production behavior changes in this
closure.

## Safety boundary

Only public Base JSON-RPC reads and existing repository evidence were used. No wallet, private key,
signature, transaction broadcast, target storage change, `deal`, `store`, private indexer, or
target implementation source was used.

## Natural direct Controller `mint2`

| Field | Result |
|---|---|
| Controller | `0x682F3a053B0260daD4EbEee3924B1618B330A200` |
| Selector | `0x4ae1f92d` |
| Fixed search range | `52,900,000..58,230,811` |
| Completed OpFees-emitting transaction set | `235` distinct transactions |
| Top-level `flashMint2` in that set | `8` |
| Top-level `mint2` in that set | `0` |
| Completed OpFees scanner RPC calls | `343` |

The OpFees scan is complete only for the event-emitting subset. A second route sampled `reserves()`
at 108 fixed boundaries, observed 15 tranche addresses, and searched transfers into the two Perp
contracts. Its first 50,000-block smoke range saw 18 matching transfers across four transactions
and no direct `mint2`. The full transfer scan did not complete because the shared public archive
endpoint returned HTTP 403.

A fresh 50,000-block official-endpoint check on 2026-11-27 stopped deterministically after the
first `eth_getLogs` request returned HTTP 429. This independently confirms that the bounded stop
condition still applies; the empty fresh result is not counted as coverage.

The existing uncommitted discovery inputs were treated as user-owned and were not modified or
staged. Their reviewed hashes are:

| SHA-256 | Path |
|---|---|
| `49fb3eb35884260fbdbd06a0a760a1dfa91bc6b2ee386ef91f9e932cf7c3bbd2` | `evidence/TARGET_DIRECT_MINT2_PUBLIC_DISCOVERY.md` |
| `0f4593cc8e77376c5aa7095935d451ea4708bd37024784c7c1f4727bac503bb0` | `evidence/target-direct-mint2-public-discovery.json` |
| `71329b65ececffee38a3e4413842ee7460ab344b1c24507753005d4fa73cd69b` | `script/scan_target_direct_mint2.py` |
| `e5dd478f44e5510e40eb8d63938d4ad1173e3fcb35a5f0964cd86025baf827e4` | `script/scan_target_direct_mint2_transfers.py` |

Conclusion: natural direct `mint2` remains **UNKNOWN**. Reopen only with a reproducible public
transaction hash or a user-authorized public archival/indexed source capable of completing the
fixed transfer scan.

## PairRouter nonzero recipient

The bounded natural archive contains two successful top-level deposits with selector
`0x0176cb45`. Both public transactions and receipts were re-read on 2026-11-27:

| Transaction | Block / index | Recipient word |
|---|---:|---|
| `0xb9a6c480839f914adaadc8c879abb0198fad386a7ef54768cecfc8ca9c21925c` | `52,391,821 / 97` | zero address |
| `0x9332e8818524e3e791f77877df8e1bfca3017483af3aaeaf017ca12c641456f7` | `52,951,098 / 93` | zero address |

Both receipts have status `1`; both calldata payloads are 516 bytes. A prior mutation to nonzero
recipient failed earlier on the original payer's allowance, so it does not establish settlement
ownership.

Conclusion: natural nonzero-recipient behavior remains **UNKNOWN**. Reopen only with an original
successful public transaction whose fourth ABI word is nonzero and whose transaction-prestate
approval is naturally valid.

## Stop decision

No new broad scan is started. Cycling providers or converting the 5.33M-block request into more
than 53,000 free-tier log queries would violate the bounded investigation scope. The coverage
ledger keeps both rows visible as `UNKNOWN`, with the completed negative subsets stated exactly.
