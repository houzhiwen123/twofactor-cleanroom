import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFile } from "node:fs/promises";

const report = JSON.parse(await readFile(new URL("../fixtures/local-production-wallet.json", import.meta.url), "utf8"));
assert.equal(report.schemaVersion, 1);
assert.equal(report.classification, "SYNTHETIC-LOCAL/PRODUCTION-UI");
assert.match(report.account, /^0x[0-9a-f]{40}$/);
assert.equal(report.observation.sendCount, 2);
assert.deepEqual(report.duplicateSubmitProtection, {
  confirmClicks: 2,
  expectedWalletTransactions: 2,
  actualWalletTransactions: 2,
  duplicateWalletTransactions: 0
});
assert.equal(report.observation.horizontalOverflow, false);
assert.equal(report.journalBeforeReload.recordCount, 2);
assert(report.journalBeforeReload.statuses.every((status) => status === "CONFIRMED"));
assert.equal(report.journalAfterReload.recordCount, 2);
assert(report.journalAfterReload.recoveredReview.includes("CONFIRMED"));
assert.equal(report.recoveryStates.pending.status, "PENDING");
assert.equal(report.recoveryStates.pending.locked, "true");
assert.equal(report.recoveryStates.pending.sendDelta, 0);
assert.match(report.recoveryStates.pending.submitText, /PENDING/);
assert.equal(report.recoveryStates.rpcUnavailable.status, "RPC_UNAVAILABLE");
assert.equal(report.recoveryStates.rpcUnavailable.locked, "true");
assert.match(report.recoveryStates.rpcUnavailable.text, /recovery will continue automatically/);
assert.equal(report.recoveryStates.reorged.status, "REORGED");
assert.equal(report.recoveryStates.reorged.locked, "true");
assert.match(report.recoveryStates.reorged.text, /chain reorganization/);
assert.equal(report.recoveryStates.confirmed.status, "CONFIRMED");
assert.equal(report.recoveryStates.confirmed.locked, "false");
assert.equal(report.narrowOverflow, false);
assert.equal(report.portfolioNarrowOverflow, false);
assert.equal(report.portfolioObservation.evidence, "TARGET-OBSERVED/LOCAL-CLEANROOM-INVENTORY");
assert(report.portfolioObservation.text.includes("$13,615,186.19"));
assert(report.portfolioObservation.text.includes("166.03886 BTC"));
assert(report.portfolioObservation.text.includes("cbBTC-Jrt"));
assert.equal(report.fixedTermObservation.selector, "0x43027cbf");
assert.equal(report.fixedTermObservation.arrayLength, "1");
assert.equal(report.fixedTermObservation.horizontalOverflow, false);
assert(report.fixedTermObservation.text.includes("FINAL_SIMULATION_NO_ONCHAIN_MIN_OUT"));
assert.equal(report.juniorKeeperObservation.noteBalance, "0.000474");
assert(report.juniorKeeperObservation.text.includes("39.928789 cbBTC-Jr"));
assert(report.juniorKeeperObservation.text.includes("PROPORTIONAL · NO DEX"));
assert.equal(report.juniorKeeperObservation.horizontalOverflow, false);
assert.equal(report.seniorKeeperObservation.noteBalance, "10.672408");
assert(report.seniorKeeperObservation.text.includes("4.376288 USDC"));
assert(report.seniorKeeperObservation.text.includes("6.306321 cbBTC-Sr"));
assert.equal(report.seniorKeeperObservation.horizontalOverflow, false);
assert.equal(report.perpRedeemObservation.amount, "80.796985");
assert(report.perpRedeemObservation.text.includes("Minimum cbBTC to receive"));
assert(report.perpRedeemObservation.text.includes("Protocol"));
assert(report.perpRedeemObservation.text.includes("Flash"));
assert.equal(report.perpRedeemObservation.horizontalOverflow, false);
assert.equal(report.historyObservation.changed, true);
assert.equal(report.historyObservation.allPointCount, 11);
assert.equal(report.historyObservation.monthPointCount, 10);
assert.match(report.historyObservation.classification, /^LOCAL-CLEANROOM/);
assert.equal(report.historyObservation.horizontalOverflow, false);
for (const method of [
  "eth_call",
  "eth_estimateGas",
  "eth_sendTransaction",
  "eth_getTransactionReceipt",
  "eth_getTransactionByHash",
  "eth_getBlockByHash",
  "eth_blockNumber"
]) {
  assert(report.observation.methods.includes(method), `missing ${method}`);
}
assert(report.observation.review.includes("CONFIRMED"));
for (const screenshot of Object.values(report.screenshots)) {
  const image = await readFile(new URL(`../fixtures/${screenshot.file}`, import.meta.url));
  assert.equal(createHash("sha256").update(image).digest("hex"), screenshot.sha256);
}

console.log("frontend production wallet browser report checks: ok");
