import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";

const report = JSON.parse(await readFile(new URL("../fixtures/desktop-wallet-acceptance-status.json", import.meta.url), "utf8"));
assert.equal(report.schemaVersion, 1);
assert.equal(report.classification, "LOCAL-CLEANROOM/DESKTOP-WALLET-ACCEPTANCE");
assert.equal(report.releaseStatus, "DESKTOP_PARTIAL_ACCEPTANCE");
assert.equal(report.environment.chainId, 31337);
assert.match(report.environment.account, /^0x[0-9a-f]{4}…[0-9a-f]{4}$/i);
assert.equal(report.environment.manifestSha256.length, 64);
assert.equal(report.environment.baselineCommit.length, 40);
assert.equal(report.safety.publicChainTransactions, 0);
assert.equal(report.safety.newConfirmedTransactions, 0);
assert.equal(report.safety.privateKeysRead, false);
assert.equal(report.safety.signaturesCaptured, false);
assert.equal(report.cases.filter(({ status }) => status === "PASS").length, 9);
assert.equal(report.cases.filter(({ status }) => status === "NOT_RUN").length, 6);
assert.equal(report.findings.filter(({ status }) => status === "FIXED_IN_WORKTREE").length, 2);
console.log("frontend desktop wallet acceptance report checks: ok");
