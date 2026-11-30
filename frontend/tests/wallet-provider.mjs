import assert from "node:assert/strict";
import {
  activateWalletConnector,
  createEip1193ProviderAdapter,
  createWalletConnector,
  resolveInjectedWalletProvider
} from "../src/wallet-provider.js";

function trackingProvider() {
  const requests = [];
  const listeners = new Map();
  return {
    requests,
    listeners,
    async request(args) {
      requests.push(args);
      return args.method === "eth_chainId" ? "0x2105" : [];
    },
    on(event, listener) {
      const entries = listeners.get(event) || new Set();
      entries.add(listener);
      listeners.set(event, entries);
    },
    removeListener(event, listener) {
      listeners.get(event)?.delete(listener);
    },
    emit(event, value) {
      for (const listener of listeners.get(event) || []) listener(value);
    }
  };
}

assert.throws(() => createEip1193ProviderAdapter(null, { id: "bad", kind: "injected" }), /provider is required/);
assert.throws(() => createEip1193ProviderAdapter({ request() {} }, { id: "bad", kind: "injected" }), /provider\.on is required/);
assert.equal(resolveInjectedWalletProvider({}), null);
assert.equal(resolveInjectedWalletProvider({ ethereum: { request() {} } }), null);

const injectedSource = trackingProvider();
const injected = createEip1193ProviderAdapter(injectedSource, {
  id: "injected-test",
  kind: "injected",
  label: "Injected test"
});
assert.equal(injected.metadata.kind, "injected");
assert.equal(injectedSource.requests.length, 0, "adapter construction must not issue RPC requests");
assert.equal(await injected.request({ method: "eth_chainId" }), "0x2105");
assert.deepEqual(injectedSource.requests, [{ method: "eth_chainId" }]);
assert.throws(() => injected.request({ method: "eth_call", params: {} }), /params must be an array/);

let observedAccount = null;
const accountListener = (accounts) => { observedAccount = accounts[0]; };
injected.on("accountsChanged", accountListener);
injectedSource.emit("accountsChanged", ["0x0000000000000000000000000000000000000001"]);
assert.equal(observedAccount, "0x0000000000000000000000000000000000000001");
injected.removeListener("accountsChanged", accountListener);
assert.equal(injectedSource.listeners.get("accountsChanged").size, 0);

const disposedListener = () => {};
injected.on("disconnect", disposedListener);
injected.dispose();
assert.equal(injectedSource.listeners.get("disconnect").size, 0);
assert.throws(() => injected.request({ method: "eth_chainId" }), /adapter is disposed/);

const walletConnectSource = trackingProvider();
let connectorCalls = 0;
const walletConnectConnector = createWalletConnector({
  id: "walletconnect-test",
  kind: "walletconnect",
  label: "WalletConnect test",
  async connect(context) {
    connectorCalls += 1;
    assert.equal(context.reason, "explicit-user-action");
    return walletConnectSource;
  }
});
const walletConnect = await activateWalletConnector(walletConnectConnector, { reason: "explicit-user-action" });
assert.equal(connectorCalls, 1);
assert.equal(walletConnect.metadata.kind, "walletconnect");
assert.equal(walletConnectSource.requests.length, 0, "connector activation must not request accounts or send transactions");

const browserSource = trackingProvider();
const browser = resolveInjectedWalletProvider({ ethereum: browserSource });
assert.equal(browser.metadata.kind, "injected");
assert.equal(browserSource.requests.length, 0);

console.log("frontend wallet-provider readiness checks: ok");

