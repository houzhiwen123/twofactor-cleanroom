import { createWalletClient, encodeCall, encodeAddressWord, encodeUintWord } from "./wallet.js";
import { fixtureConfig, parseToken, display, decodeAmounts, minimum, depositPlan, exitPlan } from "./bsc-test-model.js";

const $ = id => document.getElementById(id);
let config, projectId, provider, client, account, pending, busy = false;
function clearQuote() { pending = null; $("send").disabled = true; $("preview").textContent = ""; }
function buttons() {
  for (const id of ["faucet","approve","quote"]) $(id).disabled = busy || !account;
  $("send").disabled = busy || !pending;
  for (const id of ["connect","mobile","mode","amount"]) $(id).disabled = busy;
}
async function balances() {
  const rows = await Promise.all(Object.entries({tBTCB:"underlying",tUSD:"usd",SR:"perpSr",JR:"perpJr","稳健侧份额":"usdVault","增强侧份额":"jrVault"})
    .map(async ([label,key]) => label + "  " + display(await client.readBalance(config.contracts[key],account))));
  $("balances").textContent = rows.join("\n");
}
async function connect(mobile) {
  clearQuote();
  if (mobile) {
    const mod = await import("../vendor/walletconnect-runtime.js");
    provider = await mod.createWalletConnectProvider({chainId:97, projectId,
      metadata:{name:"BTC 双边金库测试版",url:location.origin,icons:[]},
      onDisplayUri:({svg})=>{ $("qr").innerHTML = svg; }});
    $("qr").replaceChildren();
  } else {
    provider = window.ethereum;
    if (!provider) throw new Error("请使用支持测试网的钱包浏览器或浏览器扩展。");
  }
  const local = config.chainId === 31337;
  const chain = {id:config.chainId, hexId:"0x"+config.chainId.toString(16), name:local?"Local BSC fixture":"BNB Smart Chain Testnet",
    nativeCurrency:{name:local?"Test ETH":"Test BNB",symbol:local?"ETH":"tBNB",decimals:18},rpcUrls:[local?"http://127.0.0.1:8545":"https://data-seed-prebsc-1-s1.bnbchain.org:8545"]};
  client = createWalletClient(provider,chain);
  let state = await client.accountState({requestAccounts:true});
  if (state.chainId !== chain.id) state = await client.switchToChain();
  if (!state.account || state.chainId !== chain.id) throw new Error("请切换到配置中指定的测试网络。");
  for (const key of ["underlying","usd","jrVault","usdVault","pairRouter","dexStrategy"]) {
    if (!/^0x[0-9a-f]{2,}$/i.test(await provider.request({method:"eth_getCode",params:[config.contracts[key],"latest"]}))) {
      throw new Error(key + " 地址没有部署合约，请检查本次部署清单。");
    }
  }
  for (const key of ["underlying","usd"]) {
    const dec = await provider.request({method:"eth_call",params:[{to:config.contracts[key],data:"0x313ce567"},"latest"]});
    if (BigInt(dec) !== 18n) throw new Error("代币精度与测试配置不一致。");
  }
  account = state.account; $("account").textContent = account;
  provider.on?.("chainChanged",()=>location.reload()); provider.on?.("accountsChanged",()=>location.reload());
  await balances();
}
async function plan(quote) {
  if ($("mode").value === "deposit") return depositPlan(config,account,parseToken($("amount").value.trim()),quote);
  const [cash,jr] = await Promise.all(["usdVault","jrVault"].map(k=>client.readBalance(config.contracts[k],account)));
  return exitPlan(config,cash,jr,quote);
}
async function sendRaw(to,data) {
  return client.executePlan({chainId:config.chainId,path:"test-fixture",operation:"test",approvals:[],transaction:{to,data,value:"0x0"}},account);
}
async function authorize() {
  clearQuote();
  for (const a of (await plan()).approvals) {
    if (await client.readAllowance(a.token,account,a.spender) < BigInt(a.amount)) {
      await sendRaw(a.token,encodeCall("0x095ea7b3",[encodeAddressWord(a.spender),encodeUintWord(a.amount)]));
    }
  }
  $("status").textContent = "本次额度已就绪，可以获取报价。";
}
async function prepare() {
  clearQuote();
  const operation = await plan();
  const depositing = operation.operation === "deposit";
  const result = await provider.request({method:"eth_call",params:[{from:account,...operation.transaction},"latest"]});
  const values = decodeAmounts(result, depositing?6:2);
  const labels = depositing?["稳健侧份额","增强侧份额","退回 tBTCB","退回 tUSD","退回 SR","退回 JR"]:["tUSD","tBTCB"];
  const signed = await plan(values);
  if (operation.amount !== signed.amount) throw new Error("余额发生变化，请重新报价。");
  $("preview").textContent = labels.map((label,i)=>label+"  "+display(values[i])+
    (i<2?"　最低 "+display(minimum(values[i])):"")).join("\n");
  pending = signed;
}
async function act(id,fn) {
  if (busy) return;
  busy = true; buttons(); $("status").textContent = "处理中…";
  try { await fn(); if ($("status").textContent==="处理中…") $("status").textContent="完成"; }
  catch(e) { clearQuote(); $("status").textContent = e.message || String(e); }
  finally { busy = false; buttons(); }
}
function on(id,fn) { $(id).onclick = ()=>act(id,fn); }
on("connect",()=>connect(false)); on("mobile",()=>connect(true)); on("approve",authorize); on("quote",prepare);
on("faucet",async ()=>{ clearQuote(); await sendRaw(config.contracts.underlying,encodeCall("0x40c10f19",[encodeAddressWord(account),encodeUintWord(10n**16n)])); await balances(); });
on("send",async ()=>{ const signed = pending; clearQuote(); const receipt = await client.executePlan(signed,account); $("status").textContent="已确认 "+receipt.hash; await balances(); });
$("mode").onchange = ()=>{ clearQuote(); const exit=$("mode").value==="redeem"; $("amountRow").hidden=exit; $("allocation").hidden=exit; };
$("amount").oninput = clearQuote;
try {
  const res = await fetch("/api/bsc-test"); const body = await res.json();
  if (!res.ok) throw new Error(body.error);
  config = fixtureConfig(body.manifest); projectId = body.walletConnectProjectId;
  $("network").textContent = (config.chainId===97?"BNB Smart Chain 测试网":"本地 Anvil")+" · 测试资产与模拟交易池";
  $("mobile").hidden = !(projectId && config.chainId===97);
} catch(e) { $("status").textContent=e.message; $("connect").disabled=true; }
