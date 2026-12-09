import { createReadStream, existsSync, readFileSync, statSync } from "node:fs";
import { createServer } from "node:http";
import { extname, join, normalize, resolve } from "node:path";
import { readInventoryCheckpoint, writeInventoryCheckpoint } from "./inventory-checkpoint.mjs";
import { previewLocalQuote, readFrontendConfig, readHistorySnapshot, readRuntimeSnapshot } from "./runtime.mjs";

const root = new URL(".", import.meta.url).pathname;
const port = Number(process.env.PORT || 4173);
const mime = {
  ".css": "text/css; charset=utf-8",
  ".html": "text/html; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".json": "application/json; charset=utf-8",
  ".svg": "image/svg+xml"
};

const defaultManifest = resolve(root, "../.keeper/anvil-e2e/deployment.json");
const inventoryCheckpointPath = resolve(
  root,
  process.env.FRONTEND_FIXED_TERM_CHECKPOINT || "../.keeper/frontend/fixed-term-inventory-checkpoint.json"
);
let runtimeInventoryQueue = Promise.resolve();
const securityHeaders = {
  "content-security-policy": "default-src 'self'; connect-src 'self' wss://relay.walletconnect.org https://rpc.walletconnect.org https://verify.walletconnect.org https://verify.walletconnect.com; img-src 'self' data:; style-src 'self'; script-src 'self'; object-src 'none'; base-uri 'none'; form-action 'none'",
  "permissions-policy": "camera=(), geolocation=(), microphone=()",
  "referrer-policy": "no-referrer",
  "x-content-type-options": "nosniff",
  "x-frame-options": "DENY"
};

function sendJson(response, status, body) {
  response.writeHead(status, {
    ...securityHeaders,
    "content-type": "application/json; charset=utf-8",
    "cache-control": "no-store"
  });
  response.end(JSON.stringify(body));
}

async function readJsonBody(request) {
  const chunks = [];
  let size = 0;
  for await (const chunk of request) {
    size += chunk.length;
    if (size > 16_384) throw new Error("request body is too large");
    chunks.push(chunk);
  }
  return JSON.parse(Buffer.concat(chunks).toString("utf8") || "{}");
}

function readRuntimeWithCheckpoint() {
  const task = runtimeInventoryQueue.then(async () => {
    const loaded = await readInventoryCheckpoint(inventoryCheckpointPath);
    return readRuntimeSnapshot({
      manifestPath: process.env.FRONTEND_DEPLOYMENT_MANIFEST || defaultManifest,
      rpcUrl: process.env.FRONTEND_RPC_URL,
      inventoryCheckpoint: loaded.checkpoint,
      inventoryCheckpointLoadStatus: loaded.status,
      persistInventoryCheckpoint: (checkpoint) => writeInventoryCheckpoint(inventoryCheckpointPath, checkpoint)
    });
  });
  runtimeInventoryQueue = task.then(() => undefined, () => undefined);
  return task;
}

createServer(async (request, response) => {
  const pathname = decodeURIComponent(new URL(request.url, `http://${request.headers.host}`).pathname);
  if (pathname === "/" && process.env.BSC_TEST_MANIFEST) {
    response.writeHead(302, { ...securityHeaders, location: "/bsc-test.html" });
    response.end();
    return;
  }
  if (pathname === "/api/bsc-test") {
    try {
      if (!process.env.BSC_TEST_MANIFEST) throw new Error("Set BSC_TEST_MANIFEST to the generated test deployment.");
      const manifest = JSON.parse(readFileSync(process.env.BSC_TEST_MANIFEST, "utf8"));
      if (manifest.profile !== "BSC-TEST-FIXTURE" || ![97, 31337].includes(manifest.chainId)) {
        throw new Error("Expected a test deployment on chain 97 or 31337.");
      }
      sendJson(response, 200, { manifest, walletConnectProjectId: process.env.FRONTEND_WALLETCONNECT_PROJECT_ID || "" });
    } catch (error) {
      sendJson(response, 503, { error: error.message });
    }
    return;
  }
  if (pathname === "/api/config") {
    if (request.method !== "GET") {
      sendJson(response, 405, { error: "METHOD_NOT_ALLOWED" });
      return;
    }
    try {
      sendJson(response, 200, await readFrontendConfig({
        manifestPath: process.env.FRONTEND_DEPLOYMENT_MANIFEST || defaultManifest,
        transactionMode: process.env.FRONTEND_TRANSACTION_MODE,
        walletConnectMode: process.env.FRONTEND_WALLETCONNECT_MODE,
        walletConnectProjectId: process.env.FRONTEND_WALLETCONNECT_PROJECT_ID
      }));
    } catch (error) {
      sendJson(response, 503, {
        connected: false,
        transactionMode: "preview",
        reason: "FRONTEND_CONFIG_FAILED",
        error: error instanceof Error ? error.message : String(error)
      });
    }
    return;
  }
  if (pathname === "/api/runtime") {
    if (request.method !== "GET") {
      sendJson(response, 405, { error: "METHOD_NOT_ALLOWED" });
      return;
    }
    try {
      const snapshot = await readRuntimeWithCheckpoint();
      sendJson(response, 200, snapshot);
    } catch (error) {
      sendJson(response, 503, {
        connected: false,
        classification: "LOCAL-CLEANROOM",
        reason: "RUNTIME_READ_FAILED",
        error: error instanceof Error ? error.message : String(error)
      });
    }
    return;
  }
  if (pathname === "/api/history") {
    if (request.method !== "GET") {
      sendJson(response, 405, { error: "METHOD_NOT_ALLOWED" });
      return;
    }
    try {
      sendJson(response, 200, await readHistorySnapshot({ historyPath: process.env.FRONTEND_HISTORY_FILE }));
    } catch (error) {
      sendJson(response, 503, {
        connected: false,
        classification: "LOCAL-CLEANROOM",
        reason: "HISTORY_READ_FAILED",
        error: error instanceof Error ? error.message : String(error)
      });
    }
    return;
  }
  if (pathname === "/api/quote") {
    if (request.method !== "POST") {
      sendJson(response, 405, { error: "METHOD_NOT_ALLOWED" });
      return;
    }
    try {
      const quote = await previewLocalQuote({
        manifestPath: process.env.FRONTEND_DEPLOYMENT_MANIFEST || defaultManifest,
        rpcUrl: process.env.FRONTEND_RPC_URL,
        request: await readJsonBody(request)
      });
      sendJson(response, 200, quote);
    } catch (error) {
      sendJson(response, 400, {
        classification: "LOCAL-CLEANROOM",
        error: error instanceof Error ? error.message : String(error)
      });
    }
    return;
  }
  const relative = normalize(pathname).replace(/^(\.\.(\/|\\|$))+/, "");
  let file = join(root, relative);

  if (!existsSync(file) || statSync(file).isDirectory()) file = join(root, "index.html");

  response.writeHead(200, {
    ...securityHeaders,
    "content-type": mime[extname(file)] || "application/octet-stream",
    "cache-control": "no-store"
  });
  createReadStream(file).pipe(response);
}).listen(port, "127.0.0.1", () => {
  console.log(`Clean-room research UI: http://127.0.0.1:${port}`);
});
