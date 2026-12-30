// 用移动端 UA 打开抖音 H5 分享页，抓取它发出的所有 aweme 相关接口响应。
// 目的：验证 H5(webapp) 网关是否下发 origin(原始上传) 档位。
// 用法: node cdp_h5.js <aweme_id> [port]
const AID = process.argv[2];
const PORT = process.argv[3] || 9222;
const BASE = `http://127.0.0.1:${PORT}`;
const UA = 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1';
const fs = require('fs');

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

(async () => {
  const ver = await fetch(`${BASE}/json/version`).then((r) => r.json());
  const ws = new WebSocket(ver.webSocketDebuggerUrl);
  await new Promise((res, rej) => { ws.onopen = res; ws.onerror = rej; });

  let seq = 0;
  const pending = new Map();
  const hits = [];
  const seen = [];
  const api = /aweme\/v1|aweme\/detail|iteminfo|ttwid|passport/;

  ws.onmessage = async (e) => {
    const m = JSON.parse(e.data);
    if (m.id && pending.has(m.id)) { pending.get(m.id)(m); pending.delete(m.id); return; }
    if (m.method === 'Network.responseReceived') {
      const { url, status } = m.params.response;
      const rid = m.params.requestId;
      const sid = m.sessionId;
      if (api.test(url)) {
        try {
          const body = await send('Network.getResponseBody', { requestId: rid }, sid);
          const raw = body.result?.body || '';
          const txt = body.result?.base64Encoded ? Buffer.from(raw, 'base64').toString('utf8') : raw;
          if (txt.length > 500) {
            hits.push({ url, status, txt });
            const buckets = [...new Set(txt.match(/tos-cn-v[a-z]*-[0-9a-f]+-ce/g) || [])];
            console.log(`[hit] ${status} len=${txt.length} ${url.slice(0, 110)}`);
            if (buckets.length) console.log(`      buckets: ${buckets.join(' , ')}`);
          } else {
            seen.push(`${status} ${txt.length}B ${url.slice(0, 130)}`);
          }
        } catch (err) { /* body 可能不可用 */ }
      }
    }
  };

  const send = (method, params = {}, sessionId) =>
    new Promise((res) => {
      const id = ++seq;
      pending.set(id, res);
      ws.send(JSON.stringify({ id, method, params, ...(sessionId ? { sessionId } : {}) }));
    });

  const { result: { targetId } } = await send('Target.createTarget', { url: 'about:blank' });
  const { result: { sessionId } } = await send('Target.attachToTarget', { targetId, flatten: true });

  await send('Page.enable', {}, sessionId);
  await send('Network.enable', {}, sessionId);
  await send('Emulation.setUserAgentOverride', {
    userAgent: UA, acceptLanguage: 'zh-CN,zh;q=0.9', platform: 'iPhone',
  }, sessionId);
  await send('Emulation.setDeviceMetricsOverride', {
    width: 390, height: 844, deviceScaleFactor: 3, mobile: true,
  }, sessionId);
  await send('Page.addScriptToEvaluateOnNewDocument', {
    source: `Object.defineProperty(navigator,'webdriver',{get:()=>undefined});`,
  }, sessionId);

  const target = `https://www.iesdouyin.com/share/video/${AID}/`;
  console.log('[nav]', target);
  await send('Page.navigate', { url: target }, sessionId);

  for (let i = 0; i < 40; i++) {
    if (hits.some((h) => /aweme_detail|item_list/.test(h.txt))) break;
    await sleep(500);
  }

  const all = [...new Set([].concat(...hits.map((h) => h.txt.match(/tos-cn-v[a-z]*-[0-9a-f]+-ce/g) || [])))];
  console.log('\n=== 汇总 ===');
  console.log('命中的接口数:', hits.length);
  console.log('全部 bucket:', all.join(' , ') || '(无)');
  console.log('未达阈值(空/小):');
  console.log('  ' + (seen.slice(-10).join('\n  ') || '(无)'));

  if (hits.length) {
    fs.writeFileSync(`h5_${AID}.json`, JSON.stringify(hits, null, 1));
    console.log(`[saved] h5_${AID}.json`);
  }

  await send('Target.closeTarget', { targetId });
  ws.close();
  process.exit(0);
})().catch((e) => { console.error('ERR', e); process.exit(2); });
