import { buildPairRouterDepositPlan, buildPairRouterRedeemPlan, encodeCall, encodeUintWord, encodeAddressWord } from "./wallet.js";

export function parseToken(text) {
  if (!/^\d+(\.\d{1,18})?$/.test(text)) throw new Error("请输入最多 18 位小数的正数。");
  const [whole, fraction = ""] = text.split(".");
  const raw = BigInt(whole) * 10n ** 18n + BigInt(fraction.padEnd(18, "0"));
  if (raw <= 0n) throw new Error("数量必须大于零。");
  return raw;
}
export function display(raw) {
  const text = raw.toString().padStart(19, "0");
  return (text.slice(0, -18) + "." + text.slice(-18)).replace(/\.?0+$/, "");
}
export function decodeAmounts(hex, count) {
  if (typeof hex !== "string" || !new RegExp("^0x[0-9a-fA-F]{" + count * 64 + "}$").test(hex)) {
    throw new Error("合约报价返回格式不正确。");
  }
  return Array.from({length: count}, (_, i) => BigInt("0x" + hex.slice(2 + i*64, 66 + i*64)));
}
export function fixtureConfig(m) {
  if (m?.profile !== "BSC-TEST-FIXTURE" || ![97,31337].includes(m.chainId)) throw new Error("测试网络不匹配。");
  const contracts = {};
  for (const key of ["underlying","usd","perpSr","perpJr","jrVault","srVault","usdVault","controller","dexStrategy","pairRouter"]) {
    if (!/^0x[\da-f]{40}$/i.test(m[key]) || /^0x0{40}$/i.test(m[key])) throw new Error("缺少测试合约 " + key);
    contracts[key] = m[key];
  }
  return {chainId: m.chainId, contracts, transactionMode:"enabled"};
}
export function minimum(raw) { return raw === 0n ? 0n : (raw * 995n + 999n) / 1000n; }
export function depositPlan(config, recipient, amount, quote) {
  if (quote && (!quote[0] || !quote[1])) throw new Error("该报价无法同时获得两侧份额。");
  const quarter = amount / 4n;
  if (!quarter) throw new Error("存款金额太小。");
  const plan = buildPairRouterDepositPlan({config, recipient, underlyingIn:amount, underlyingToTrade:quarter,
    jrUnderlyingIn:quarter, minUsdNotes:quote ? minimum(quote[0]) : 0n, minUnderlyingNotes:quote ? minimum(quote[1]) : 0n});
  // The dual-input selector offers unspent BTC to the JR vault together with newly minted JR.
  // Its recipient is msg.sender. The legacy typed selector offers only JR to that vault.
  const {usdVault, jrVault, dexStrategy} = config.contracts;
  const max = (1n << 256n) - 1n;
  plan.transaction.data = encodeCall("0x0176cb45", [
    ...[usdVault, jrVault, dexStrategy].map(encodeAddressWord),
    ...[0n, amount, 0n, quarter, 0n, quarter, BigInt(plan.minOut.usdNotes), BigInt(plan.minOut.underlyingNotes), 0n, max, 0n, max, 1n].map(encodeUintWord)
  ]);
  return plan;
}
export function exitPlan(config, usdNotes, jrNotes, quote) {
  if (quote && !quote[1]) throw new Error("该报价没有可领取的 tBTCB。");
  return buildPairRouterRedeemPlan({config, usdNotes, underlyingNotes:jrNotes, maxUsdRetained:0n,
    minUsdOut:quote ? minimum(quote[0]) : 0n, minUnderlyingOut:quote ? minimum(quote[1]) : 0n});
}
