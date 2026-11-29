import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import {
  buildAssetHistory,
  filterHistoryRange,
  formatPercent,
  formatRoundedFundingPercent,
  juniorExposureMultiple,
  seniorFundingApyPercent,
  trailingJuniorExposure,
  trailingSeniorYieldPercent
} from "../src/chart-data.js";

const observation = JSON.parse(await readFile(new URL("../fixtures/target-connected-data-observations.json", import.meta.url), "utf8"));
const analysis = JSON.parse(await readFile(new URL("../fixtures/target-chart-semantics.json", import.meta.url), "utf8"));
const events = observation.publicRequests.find((entry) => entry.route === "/senior" && entry.url.endsWith("/rebalance-events")).publicProtocolData;
const asOfTimestamp = Math.floor(Date.parse(observation.observedAt) / 1000);

assert.equal(events.length, 79);
assert.equal(filterHistoryRange(events, "1W", asOfTimestamp).length, 7);
assert.equal(filterHistoryRange(events, "ALL", asOfTimestamp).length, 79);
assert.equal(buildAssetHistory(events, "1M", asOfTimestamp).selected.length, 30);
assert.equal(formatRoundedFundingPercent(seniorFundingApyPercent(events.at(-1))), analysis.targetDisplay.seniorCurrentApy);
assert.equal(formatPercent(trailingSeniorYieldPercent(events, asOfTimestamp)), analysis.targetDisplay.seniorSevenDayYield);
assert.equal(`${juniorExposureMultiple(events.at(-1)).toFixed(2)}x`, analysis.targetDisplay.juniorCurrentExposure);
assert.equal(`${trailingJuniorExposure(events, asOfTimestamp).toFixed(2)}x`, analysis.targetDisplay.juniorSevenDayExposure);
assert.equal(analysis.derived.seniorSevenDayMatchesDisplay, true);
assert.equal(analysis.evidenceGrades.seniorCurrentApy, "SUPPORTED-CANDIDATE/ONE-SNAPSHOT-NOT-UNIQUE");
assert.equal(analysis.evidenceGrades.rangeBoundaries, "OBSERVED-CONTROLS/EXACT-CUTOFF-UNKNOWN");

console.log("frontend target chart semantics checks: 79 events, exact 7D display match");
