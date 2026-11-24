# Round 18 — Controller oracle cache boundaries

Target traces show `underlyingOracle.cachePrice()` as the first external call and `resetCache()` as
the last external call on success for `flashMint2()` (`round10_lazy_flashmint_trace.log:773,1519`),
`rollover()` (`round9_t1_rollover.log:697,1522`), and `rebalance()`
(`round8_rebalance_trace.log:756,1340`). `upkeep()` retains its existing cache/reset behavior.

The clean-room Controller caches after the pause check in `flashMint2()`, `rollover()`, `rebalance()`,
and `upkeep()`. `flashMint2()` caches before quoting; `rollover()` caches before recovery; and
`rebalance()` caches before checking the rebalance window. Successful calls reset the cache last,
with `rebalance()` resetting after its timestamp update.

**UNKNOWN:** The target ordering of `cachePrice()` relative to pause/window revert checks when the
oracle itself reverts has not been established. The clean-room implementation places it after the
pause check; in `rebalance()` it is before the window checks.
