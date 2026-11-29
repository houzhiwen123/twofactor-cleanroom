# Target remaining UNKNOWNs — bounded evidence closure

## Scope and result

This evidence round started from local commit
`9a7a57c16464c9bc5b4e051cea11ebda5dbbb012`. It used only public Base read-only RPC data,
existing repository evidence and the public Solidity metadata pointer embedded in the deployed
PairRouter bytecode. It used no wallet, private key, signature, broadcast transaction, target
storage mutation, manufactured target balance or target source code.

The three remaining items are still **UNKNOWN**, but their evidence boundaries are now narrower
and reproducible:

| Item | New bounded result | Status |
|---|---|---|
| Natural top-level Controller `mint2` | The previously completed OpFees-bearing subset contains 235 transactions over blocks `52,900,000–58,230,811`: eight top-level `flashMint2` calls and zero top-level `mint2` calls. The separate tranche-transfer route remains incomplete because the public archive RPC rejected the scan. This is absence in a bounded subset, not proof that natural `mint2` never occurred. | UNKNOWN |
| PairRouter deposit selector `0x0176cb45` and nonzero recipient | Both known successful natural calls were re-read on 2026-11-29. Each has 516-byte calldata, success status `1`, and ABI word four equal to the zero address. A bounded broader notes-transfer query was rejected by the public RPC with HTTP 429 and produced no additional coverage. | UNKNOWN |
| PairRouter redeem selector `0xb2a72016` | The observed 15-word layout and behavior remain target-confirmed, but the original Solidity name/signature remains unpublished in the available evidence. | UNKNOWN |

No production contract was changed. The exact function behavior already covered by fork probes and
local differentials remains valid; only the missing natural-history or metadata claim stays open.

## PairRouter public metadata pointer

At Base block `54,990,962`, the direct PairRouter runtime at
`0x97c521D21468022E205d8A57b2fcaeE33d6714d6` ends with:

```text
a2646970667358221220f0c14121d0f6a697abbd033d134ffb820a7e62d02a4ef42121df63657d1c00be64736f6c63430008230033
```

The CBOR trailer contains:

- Solidity compiler marker `0.8.35`;
- IPFS multihash
  `1220f0c14121d0f6a697abbd033d134ffb820a7e62d02a4ef42121df63657d1c00be`;
- CIDv0 `QmeYTULhppG2wuCD88zEWmVgLBCo5eXV2eY9epfk9UnmEd`.

This is a public, bytecode-anchored route that could settle both original PairRouter signatures by
reading the metadata ABI only. Three bounded gateway attempts (`ipfs.io`, `dweb.link`, `w3s.link`)
timed out, so no ABI was obtained and no signature is claimed. The target source content was not
requested or read.

## Natural PairRouter recipient vectors

`script/check_pair_router_recipient_vectors.py` revalidated both archived successful deposits:

| Transaction | Block / index | Calldata bytes | Recipient | Status |
|---|---:|---:|---|---:|
| `0xb9a6c480839f914adaadc8c879abb0198fad386a7ef54768cecfc8ca9c21925c` | `52,391,821 / 97` | `516` | zero address | `1` |
| `0x9332e8818524e3e791f77877df8e1bfca3017483af3aaeaf017ca12c641456f7` | `52,951,098 / 93` | `516` | zero address | `1` |

The zero address is therefore target-confirmed for these two calls only. It does not prove that a
nonzero recipient is invalid or that no natural nonzero-recipient call exists.

The additional bounded query covered Vault-note `Transfer` logs whose sender was the PairRouter,
over blocks `52,000,000–58,230,811` and the two known notes contracts
`0xe356…75F3` and `0xebEe…39DB`. The official public RPC returned HTTP 429 after bounded retries.
That failed request is recorded as an environment limitation, not as negative chain evidence.

## Direct `mint2` boundary

The exact target selector is `0x4ae1f92d`. Existing synthetic fork probes already constrain the
ABI, rounding, fee guard, value-cap and registered-tranche behavior. What remains unknown is only
natural top-level usage and its resulting reserve composition.

The completed OpFees-event subset is the strongest available natural-history evidence:

```text
blocks: 52,900,000–58,230,811
OpFees-bearing transactions: 235
top-level flashMint2: 8
top-level mint2: 0
RPC calls: 343
```

The tranche-transfer route sampled 15 tranches and found no direct `mint2` in its 50,000-block
smoke range, but the full route was rejected by public archive endpoints (HTTP 403/429). Therefore
the correct conclusion is “not observed in the completed bounded subset”, not “the protocol never
uses `mint2`.”

## Stop rule and next admissible evidence

Further work must not become an unbounded chain scan. Any of the following settles or materially
advances an item:

1. successful retrieval of the bytecode-anchored metadata CID, extracting **ABI only**;
2. a public natural PairRouter deposit hash whose original fourth word is nonzero;
3. a public natural Controller transaction whose top-level selector is `0x4ae1f92d`;
4. an archive RPC capable of completing a predeclared finite block range without account, wallet
   or target-state mutation.

Until then, all three rows remain explicitly UNKNOWN and production behavior must not be changed
to imitate an unproved rule.
