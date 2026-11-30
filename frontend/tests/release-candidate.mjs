import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFile } from "node:fs/promises";

const frontendRoot = new URL("../", import.meta.url);
const report = JSON.parse(await readFile(new URL("fixtures/production-release-candidate.json", frontendRoot), "utf8"));
const abi = JSON.parse(await readFile(new URL("abi/read-only-abi.lock.json", frontendRoot), "utf8"));
const sha256 = (value) => createHash("sha256").update(value).digest("hex");

assert.equal(report.schemaVersion, 2);
assert.equal(report.classification, "LOCAL-CLEANROOM/PRODUCTION-CANDIDATE");
assert.equal(report.release, "frontend-production-candidate-rc1");
assert.match(report.repositoryHead, /^[0-9a-f]{40}$/);
assert.equal(report.worktreeState, "UNCOMMITTED-RESEARCH-CANDIDATE");
assert.deepEqual(report.implementedRoutes, ["/", "/junior", "/senior", "/portfolio", "/dash", "/keepers", "/keepers/advanced", "/keepers/activity"]);
assert.deepEqual(report.transport, abi.surface.transport);
assert.deepEqual(report.transport.rpcMethods, ["eth_chainId", "eth_blockNumber", "eth_getBlockByNumber", "eth_call", "eth_getLogs"]);
assert.equal(report.transport.loopbackOnly, true);
assert.equal(report.transport.signing, false);
assert.equal(report.transport.broadcast, false);
assert.equal(report.httpBoundary.bind, "127.0.0.1");
assert.equal(report.httpBoundary.runtimePostStatus, 405);
assert.equal(report.httpBoundary.quoteGetStatus, 405);
assert.equal(report.evidence.quoteScenarios, 6);
assert.equal(report.evidence.failureStates, 10);
assert.equal(report.evidence.routeStates, 16);
assert.equal(report.evidence.targetPublicRoutes, 4);
assert.equal(report.evidence.targetLiveVisualStates, 16);
assert.equal(report.evidence.visualDifferentialStates, 16);
assert.equal(report.evidence.targetConnectedDataRoutes, 4);
assert(report.evidence.targetPublicDataRequests > 0);
assert.equal(report.evidence.targetSyntheticConnectedStates, 1);
assert.equal(report.evidence.targetChartEvents, 79);
assert.equal(report.evidence.targetChartExactDisplayMatches, 1);
assert.equal(report.evidence.targetChartCurrentApyExactMatches, 7);
assert.equal(report.evidence.targetJuniorSevenDayExactMatches, 5);
assert.equal(report.evidence.targetRangeBoundaryExactStates, 12);
assert.equal(report.evidence.targetNaturalPortfolioExactRows, 3);
assert.equal(report.evidence.targetPartialMatureTrancheBoundary, "BOUNDED-NO-NATURAL-PARTIAL-MATURE-VECTOR");
assert.equal(report.evidence.targetNaturalPartialMatureVectors, 0);
assert.equal(report.evidence.targetNaturalActionFlows, 5);
assert.equal(report.evidence.targetNaturalBlockedTransactionAttempts, 5);
assert.equal(report.evidence.targetNaturalSignatureAttempts, 0);
assert.equal(report.evidence.targetNaturalBroadcastAttempts, 0);
assert.equal(report.evidence.targetNaturalPostSignatureState, "UNKNOWN");
assert.equal(report.evidence.targetLocalNaturalPreSignatureMatches, 5);
assert.equal(report.evidence.targetLocalNaturalActionGaps, 0);
assert.equal(report.evidence.targetLocalNaturalPostSignatureUnknown, 5);
assert.equal(report.evidence.localFixedTermInventoryAfter, report.evidence.localFixedTermInventoryBefore + 1);
assert.equal(report.evidence.localFixedTermEventCandidates, report.evidence.localFixedTermInventoryAfter - 1);
assert.equal(report.evidence.localFixedTermDuplicateRows, 0);
assert.equal(report.evidence.localFixedTermCheckpointAfterStatus, "RESUMED");
assert.equal(report.evidence.localFixedTermCheckpointRepeatedStatus, "RESUMED");
assert.equal(report.evidence.localFixedTermCheckpointRepeatedScannedBlocks, 0);
assert(report.capabilityAudit.every((item) => item.present === false && item.allowed === false));
assert(report.gatedAudit.every((item) => item.presentInWalletModule && !item.presentOutsideWalletModule));
assert.equal(report.transactionMode.default, "preview");
assert.equal(report.transactionMode.chainId, 8453);
assert.equal(report.transactionMode.receiptConfirmation, true);
assert(report.unknownStates.length > 0);

for (const [relative, expected] of Object.entries(report.sourceHashes)) {
  const actual = sha256(await readFile(new URL(relative, frontendRoot)));
  assert.equal(actual, expected, `${relative}: release-candidate hash mismatch`);
}

console.log("frontend production release-candidate checks: ok");
