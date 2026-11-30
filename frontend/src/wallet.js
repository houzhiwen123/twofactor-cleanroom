export const BASE_CHAIN = Object.freeze({
  id: 8453,
  hexId: "0x2105",
  name: "Base",
  nativeCurrency: Object.freeze({ name: "Ether", symbol: "ETH", decimals: 18 }),
  rpcUrls: Object.freeze(["https://mainnet.base.org"]),
  blockExplorerUrls: Object.freeze(["https://basescan.org"])
});

export const TX_SELECTORS = Object.freeze({
  allowance: "0xdd62ed3e",
  approve: "0x095ea7b3",
  balanceOf: "0x70a08231",
  controllerFlashMint: "0x00a9fae0",
  controllerFlashRedeem: "0x6366884c",
  bondsManagerRedeemAll: "0x43027cbf",
  vaultDeposit: "0xe2bbb158",
  vaultRedeem: "0xdb006a75",
  routerDepositUnderlying: "0x13297e55",
  routerRedeemUnderlying: "0x62c73c62"
});

const MAX_UINT256 = (1n << 256n) - 1n;

function requireAddress(value, label) {
  if (typeof value !== "string" || !/^0x[0-9a-fA-F]{40}$/.test(value)) {
    throw new Error(`${label} is not a valid address`);
  }
  return value;
}

function requireUint(value, label) {
  const amount = BigInt(value);
  if (amount < 0n || amount > MAX_UINT256) throw new Error(`${label} is outside uint256`);
  return amount;
}

export function encodeUintWord(value) {
  return requireUint(value, "uint256").toString(16).padStart(64, "0");
}

export function encodeAddressWord(value) {
  return requireAddress(value, "address").slice(2).toLowerCase().padStart(64, "0");
}

export function encodeCall(selector, words = []) {
  if (!/^0x[0-9a-fA-F]{8}$/.test(selector)) throw new Error("invalid function selector");
  return `${selector.toLowerCase()}${words.join("")}`;
}

function encodeBytes32Word(value, label) {
  if (typeof value !== "string" || !/^0x[0-9a-fA-F]{64}$/.test(value)) {
    throw new Error(`${label} is not a valid bytes32`);
  }
  return value.slice(2).toLowerCase();
}

export function encodeFixedTermRedeemAll(redeemOps) {
  if (!Array.isArray(redeemOps) || redeemOps.length === 0) {
    throw new Error("at least one fixed-term bond is required");
  }
  const body = redeemOps.flatMap((op, index) => {
    const bondID = encodeBytes32Word(op?.bondID, `bond ${index} id`);
    const srAmtAvail = requireUint(op?.srAmtAvail ?? 0, `bond ${index} senior amount`);
    const jrAmtAvail = requireUint(op?.jrAmtAvail ?? 0, `bond ${index} junior amount`);
    if (srAmtAvail === 0n && jrAmtAvail === 0n) {
      throw new Error(`bond ${index} has no tranche balance to redeem`);
    }
    return [bondID, encodeUintWord(srAmtAvail), encodeUintWord(jrAmtAvail)];
  });
  return encodeCall(TX_SELECTORS.bondsManagerRedeemAll, [
    encodeUintWord(32),
    encodeUintWord(redeemOps.length),
    ...body
  ]);
}

export function buildFixedTermRedemptionPlan({ config, redeemOps, expectedUnderlying = 0 }) {
  if (config?.transactionMode !== "enabled") throw new Error("transaction mode is disabled");
  const manager = requireAddress(config?.contracts?.manager, "BondsManager");
  const expectedOut = requireUint(expectedUnderlying, "expected underlying output");
  return {
    chainId: Number(config.chainId),
    product: "fixed-term",
    path: "portfolio",
    operation: "redeem",
    amount: redeemOps.reduce(
      (total, op) => total + requireUint(op?.srAmtAvail ?? 0, "senior amount") + requireUint(op?.jrAmtAvail ?? 0, "junior amount"),
      0n
    ).toString(),
    expectedOut: expectedOut.toString(),
    minOut: "0",
    slippageBps: 0,
    protection: "FINAL_SIMULATION_NO_ONCHAIN_MIN_OUT",
    approvals: [],
    transaction: { to: manager, data: encodeFixedTermRedeemAll(redeemOps), value: "0x0" }
  };
}

function decodeUintResult(value) {
  if (typeof value !== "string" || !/^0x[0-9a-fA-F]{64,}$/.test(value)) {
    throw new Error("wallet returned an invalid uint256 result");
  }
  return BigInt(`0x${value.slice(2, 66)}`);
}

export function applySlippageBps(value, slippageBps) {
  const amount = requireUint(value, "quoted output");
  const bps = Number(slippageBps);
  if (!Number.isInteger(bps) || bps < 0 || bps > 5_000) {
    throw new Error("slippage must be between 0 and 5000 bps");
  }
  return amount * BigInt(10_000 - bps) / 10_000n;
}

function productConfig(config, product) {
  const value = config?.products?.[product];
  if (!value) throw new Error("unsupported product");
  return {
    side: product,
    vault: requireAddress(value.vault, `${product} vault`),
    perp: requireAddress(value.perp, `${product} perp`)
  };
}

function outputFromQuote(product, path, operation, quote) {
  const fields = quote?.fields;
  if (!fields) throw new Error("a successful quote is required");
  if (operation === "redeem") return requireUint(fields.underlyingOut, "underlying output");
  if (path === "direct") {
    return requireUint(product.side === "senior" ? fields.srOut : fields.jrOut, "perp output");
  }
  return requireUint(fields.notesOut, "notes output");
}

function approval(token, spender, amount, symbol) {
  const required = requireUint(amount, `${symbol} approval`);
  if (required === 0n) return null;
  return {
    token: requireAddress(token, `${symbol} token`),
    spender: requireAddress(spender, `${symbol} spender`),
    amount: required.toString(),
    symbol
  };
}

export function buildExecutionPlan({
  config,
  product,
  path,
  operation,
  amount,
  quote,
  slippageBps = 50,
  maxIters = 1
}) {
  if (config?.transactionMode !== "enabled") throw new Error("transaction mode is disabled");
  if (!quote || quote.product !== product || quote.path !== path || quote.operation !== operation) {
    throw new Error("quote does not match the selected trade");
  }
  if (!["direct", "vault", "router"].includes(path)) throw new Error("unsupported trade path");
  if (!["mint", "redeem"].includes(operation)) throw new Error("unsupported operation");

  const selected = productConfig(config, product);
  const contracts = config.contracts || {};
  const controller = requireAddress(contracts.controller, "controller");
  const underlying = requireAddress(contracts.underlying, "underlying");
  const router = requireAddress(contracts.underlyingRouter, "underlying router");
  const input = requireUint(amount, "trade amount");
  if (input === 0n) throw new Error("trade amount must be positive");
  const expectedOut = outputFromQuote(selected, path, operation, quote);
  const minOut = applySlippageBps(expectedOut, slippageBps);
  const approvals = [];
  let target;
  let data;
  let protection = "ONCHAIN_MIN_OUT";

  if (path === "direct") {
    target = controller;
    if (operation === "mint") {
      approvals.push(approval(underlying, controller, input, "cbBTC"));
      data = encodeCall(TX_SELECTORS.controllerFlashMint, selected.side === "senior"
        ? [encodeUintWord(input), encodeUintWord(0), encodeUintWord(minOut), encodeUintWord(0)]
        : [encodeUintWord(0), encodeUintWord(input), encodeUintWord(0), encodeUintWord(minOut)]);
    } else {
      approvals.push(approval(selected.perp, controller, input, selected.side === "senior" ? "cbBTC-Sr" : "cbBTC-Jr"));
      data = encodeCall(TX_SELECTORS.controllerFlashRedeem, selected.side === "senior"
        ? [encodeUintWord(input), encodeUintWord(0), encodeUintWord(minOut)]
        : [encodeUintWord(0), encodeUintWord(input), encodeUintWord(minOut)]);
    }
  } else if (path === "vault") {
    target = selected.vault;
    protection = "SIMULATION_ONLY_NO_ONCHAIN_MIN_OUT";
    if (operation === "mint") {
      const underlyingIn = requireUint(quote.fields.underlyingIn, "quoted underlying input");
      const perpIn = requireUint(quote.fields.perpIn, "quoted perp input");
      approvals.push(approval(underlying, selected.vault, underlyingIn, "cbBTC"));
      approvals.push(approval(selected.perp, selected.vault, perpIn, selected.side === "senior" ? "cbBTC-Sr" : "cbBTC-Jr"));
      data = encodeCall(TX_SELECTORS.vaultDeposit, [encodeUintWord(underlyingIn), encodeUintWord(perpIn)]);
    } else {
      data = encodeCall(TX_SELECTORS.vaultRedeem, [encodeUintWord(input)]);
    }
  } else {
    target = router;
    if (operation === "mint") {
      const iterations = Number(maxIters);
      if (!Number.isInteger(iterations) || iterations < 0 || iterations > 32) {
        throw new Error("max iterations must be between 0 and 32");
      }
      approvals.push(approval(underlying, router, input, "cbBTC"));
      data = encodeCall(TX_SELECTORS.routerDepositUnderlying, [
        encodeAddressWord(selected.vault),
        encodeUintWord(input),
        encodeUintWord(minOut),
        encodeUintWord(iterations)
      ]);
    } else {
      approvals.push(approval(selected.vault, router, input, "Vault notes"));
      data = encodeCall(TX_SELECTORS.routerRedeemUnderlying, [
        encodeAddressWord(selected.vault),
        encodeUintWord(input),
        encodeUintWord(minOut)
      ]);
    }
  }

  return {
    chainId: Number(config.chainId),
    product,
    path,
    operation,
    amount: input.toString(),
    expectedOut: expectedOut.toString(),
    minOut: minOut.toString(),
    slippageBps: Number(slippageBps),
    protection,
    approvals: approvals.filter(Boolean),
    transaction: { to: target, data, value: "0x0" }
  };
}

export function providerErrorMessage(error) {
  const code = error?.code ?? error?.error?.code;
  const message = error?.shortMessage || error?.message || error?.error?.message || String(error);
  const data = error?.data || error?.error?.data;
  const selector = typeof data === "string" && data.startsWith("0x") && data.length >= 10 ? data.slice(0, 10) : null;
  if (code === 4001) return "Wallet request rejected by user";
  if (code === 4902) return "Base network is not configured in this wallet";
  return selector ? `${message} (${selector})` : message;
}

function bumpGas(value) {
  const gas = BigInt(value);
  return `0x${(gas * 12n / 10n).toString(16)}`;
}

export function createWalletClient(provider = globalThis?.ethereum) {
  if (!provider || typeof provider.request !== "function") return null;
  const request = (method, params = []) => provider.request({ method, params });

  async function accountState({ requestAccounts = false } = {}) {
    const [accounts, chainHex] = await Promise.all([
      request(requestAccounts ? "eth_requestAccounts" : "eth_accounts"),
      request("eth_chainId")
    ]);
    return {
      account: Array.isArray(accounts) && accounts[0] ? requireAddress(accounts[0], "wallet account") : null,
      chainId: Number(BigInt(chainHex)),
      connected: Boolean(Array.isArray(accounts) && accounts[0])
    };
  }

  async function switchToBase() {
    try {
      await request("wallet_switchEthereumChain", [{ chainId: BASE_CHAIN.hexId }]);
    } catch (error) {
      if (error?.code !== 4902) throw error;
      await request("wallet_addEthereumChain", [{
        chainId: BASE_CHAIN.hexId,
        chainName: BASE_CHAIN.name,
        nativeCurrency: BASE_CHAIN.nativeCurrency,
        rpcUrls: [...BASE_CHAIN.rpcUrls],
        blockExplorerUrls: [...BASE_CHAIN.blockExplorerUrls]
      }]);
    }
    return accountState();
  }

  async function readBalance(token, account) {
    const result = await request("eth_call", [{
      to: requireAddress(token, "balance token"),
      data: encodeCall(TX_SELECTORS.balanceOf, [encodeAddressWord(account)])
    }, "latest"]);
    return decodeUintResult(result);
  }

  async function readAllowance(token, owner, spender) {
    const result = await request("eth_call", [{
      to: requireAddress(token, "allowance token"),
      data: encodeCall(TX_SELECTORS.allowance, [encodeAddressWord(owner), encodeAddressWord(spender)])
    }, "latest"]);
    return decodeUintResult(result);
  }

  async function prepareTransaction(account, transaction) {
    const tx = { from: requireAddress(account, "transaction account"), ...transaction };
    await request("eth_call", [tx, "latest"]);
    tx.gas = bumpGas(await request("eth_estimateGas", [tx]));
    return tx;
  }

  async function waitForReceipt(hash, { timeoutMs = 180_000, pollMs = 1_200 } = {}) {
    const deadline = Date.now() + timeoutMs;
    while (Date.now() < deadline) {
      const receipt = await request("eth_getTransactionReceipt", [hash]);
      if (receipt) {
        if (BigInt(receipt.status ?? "0x0") !== 1n) throw new Error(`transaction failed: ${hash}`);
        return receipt;
      }
      await new Promise((resolve) => setTimeout(resolve, pollMs));
    }
    throw new Error(`transaction receipt timed out: ${hash}`);
  }

  async function executePlan(plan, account, onUpdate = () => {}) {
    const active = await accountState();
    if (!active.connected || active.account.toLowerCase() !== account.toLowerCase()) throw new Error("wallet account changed");
    if (active.chainId !== plan.chainId) throw new Error(`wallet must be on chain ${plan.chainId}`);

    for (let index = 0; index < plan.approvals.length; index += 1) {
      const item = plan.approvals[index];
      const current = await readAllowance(item.token, account, item.spender);
      if (current >= BigInt(item.amount)) {
        onUpdate({ phase: "approval-skipped", index, symbol: item.symbol });
        continue;
      }
      onUpdate({ phase: "approval-signature", index, symbol: item.symbol });
      const approvalTx = await prepareTransaction(account, {
        to: item.token,
        data: encodeCall(TX_SELECTORS.approve, [encodeAddressWord(item.spender), encodeUintWord(item.amount)]),
        value: "0x0"
      });
      const hash = await request("eth_sendTransaction", [approvalTx]);
      onUpdate({ phase: "approval-pending", index, symbol: item.symbol, hash });
      await waitForReceipt(hash);
      onUpdate({ phase: "approval-confirmed", index, symbol: item.symbol, hash });
    }

    onUpdate({ phase: "simulation" });
    const prepared = await prepareTransaction(account, plan.transaction);
    onUpdate({ phase: "transaction-signature" });
    const hash = await request("eth_sendTransaction", [prepared]);
    onUpdate({ phase: "transaction-pending", hash });
    const receipt = await waitForReceipt(hash);
    onUpdate({ phase: "confirmed", hash, receipt });
    return { hash, receipt };
  }

  function on(event, listener) {
    provider.on?.(event, listener);
    return () => provider.removeListener?.(event, listener);
  }

  return { accountState, executePlan, on, readAllowance, readBalance, switchToBase, waitForReceipt };
}
