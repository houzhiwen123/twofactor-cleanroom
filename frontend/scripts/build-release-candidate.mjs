import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { mkdir, readFile, writeFile } from "node:fs/promises";
import { dirname, resolve } from "node:path";

const frontendRoot = resolve(new URL("..", import.meta.url).pathname);
const repositoryRoot = resolve(frontendRoot, "..");
const outputPath = resolve(frontendRoot, "fixtures/read-only-release-candidate.json");
const readJson = async (relative) => JSON.parse(await readFile(resolve(frontendRoot, relative), "utf8"));
const sha256 = (value) => createHash("sha256").update(value).digest("hex");

const sourceFiles = [
  "abi/read-only-abi.lock.json",
  "fixtures/local-browser-layout.json",
  "fixtures/local-failure-state-matrix.json",
  "fixtures/local-public-route-matrix.json",
  "fixtures/local-vault-pair-quotes.json",
  "fixtures/target-public-route-observations.json",
  "src/app.js",
  "src/model.js",
  "runtime.mjs",
  "server.mjs",
  "styles.css",
  "package.json",
  "README.md"
];
const sourceHashes = {};
for (const relative of sourceFiles) sourceHashes[relative] = sha256(await readFile(resolve(frontendRoot, relative)));

const [abi, quoteReport, failureReport, routeReport, targetRoutes] = await Promise.all([
  readJson("abi/read-only-abi.lock.json"),
  readJson("fixtures/local-browser-layout.json"),
  readJson("fixtures/local-failure-state-matrix.json"),
  readJson("fixtures/local-public-route-matrix.json"),
  readJson("fixtures/target-public-route-observations.json")
]);
const productionSource = await Promise.all(["runtime.mjs", "server.mjs", "src/app.js"].map((relative) => readFile(resolve(frontendRoot, relative), "utf8")));
const forbiddenCapabilities = [
  "eth_sendTransaction",
  "eth_sendRawTransaction",
  "personal_sign",
  "eth_signTransaction",
  "wallet_requestPermissions",
  "wallet_switchEthereumChain",
  "window.ethereum"
];
const capabilityAudit = forbiddenCapabilities.map((capability) => ({
  capability,
  present: productionSource.some((source) => source.includes(capability))
}));
assert(capabilityAudit.every((item) => item.present === false));

const report = {
  schemaVersion: 1,
  classification: "LOCAL-CLEANROOM/READ-ONLY-RC",
  release: "frontend-read-only-rc1",
  repositoryHead: execFileSync("git", ["rev-parse", "HEAD"], { cwd: repositoryRoot, encoding: "utf8" }).trim(),
  worktreeState: "UNCOMMITTED-RESEARCH-CANDIDATE",
  observedThrough: targetRoutes.observedAt,
  implementedRoutes: ["/", "/junior", "/senior", "/portfolio", "/dash", "/keepers", "/keepers/advanced", "/keepers/activity"],
  transport: abi.surface.transport,
  httpBoundary: routeReport.httpBoundary,
  capabilityAudit,
  evidence: {
    quoteViewports: quoteReport.viewports.length,
    quoteScenarios: quoteReport.viewports.reduce((total, viewport) => total + viewport.scenarios.length, 0),
    failureViewports: failureReport.viewports.length,
    failureStates: failureReport.viewports.reduce((total, viewport) => total + viewport.states.length, 0),
    routeViewports: routeReport.viewports.length,
    routeStates: routeReport.viewports.reduce((total, viewport) => total + viewport.routes.length, 0),
    targetPublicRoutes: targetRoutes.routes.length
  },
  unknownStates: targetRoutes.unknownStates,
  sourceHashes
};
await mkdir(dirname(outputPath), { recursive: true });
await writeFile(outputPath, `${JSON.stringify(report, null, 2)}\n`);
console.log(`read-only release candidate: ${report.implementedRoutes.length} routes, ${report.evidence.routeStates} browser states, ${Object.keys(sourceHashes).length} frozen files`);
