import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFile } from "node:fs/promises";

const report = JSON.parse(await readFile(new URL("../fixtures/local-production-wallet.json", import.meta.url), "utf8"));
assert.equal(report.schemaVersion, 1);
assert.equal(report.classification, "SYNTHETIC-LOCAL/PRODUCTION-UI");
assert.match(report.account, /^0x[0-9a-f]{40}$/);
assert.equal(report.observation.sendCount, 2);
assert.equal(report.observation.horizontalOverflow, false);
assert.equal(report.narrowOverflow, false);
assert.equal(report.portfolioNarrowOverflow, false);
assert.equal(report.portfolioObservation.evidence, "TARGET-OBSERVED/SYNTHETIC-READ-ONLY-PROVIDER");
assert(report.portfolioObservation.text.includes("$164,000.00"));
assert(report.portfolioObservation.text.includes("2.00000 BTC"));
assert(report.portfolioObservation.text.includes("No fixed-term tranches"));
assert.equal(report.historyObservation.changed, true);
assert.equal(report.historyObservation.allPointCount, 11);
assert.equal(report.historyObservation.monthPointCount, 10);
assert.match(report.historyObservation.classification, /^LOCAL-CLEANROOM/);
assert.equal(report.historyObservation.horizontalOverflow, false);
for (const method of ["eth_call", "eth_estimateGas", "eth_sendTransaction", "eth_getTransactionReceipt"]) {
  assert(report.observation.methods.includes(method), `missing ${method}`);
}
assert(report.observation.review.includes("CONFIRMED"));
for (const screenshot of Object.values(report.screenshots)) {
  const image = await readFile(new URL(`../fixtures/${screenshot.file}`, import.meta.url));
  assert.equal(createHash("sha256").update(image).digest("hex"), screenshot.sha256);
}

console.log("frontend production wallet browser report checks: ok");
