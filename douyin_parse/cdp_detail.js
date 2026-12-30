// 通过 CDP 让真实 Chromium 自己完成 a_bogus / uifid / __ac_signature 签名，
// 截获 /aweme/v1/web/aweme/detail/ 的响应，提取全部 bit_rate 档位。
// 用法: node cdp_detail.js <aweme_id> [port]
const AID = process.argv[2];
const PORT = process.argv[3] || 9222;
const BASE = `http://127.0.0.1:${PORT}`;
const UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/156.0.0.0 Safari/537.36';

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

(async () => {
  const ver = await fetch(`${BASE}/json/version`).then((r) => r.json());
  const ws = new WebSocket(ver.webSocketDebuggerUrl);
  await new Promise((res, rej) => { ws.onopen = res; ws.onerror = rej; });

  let seq = 0;
  const pending = new Map();
  const hits = [];      // 命中的 detail 响应
  const seen = [];      // 所有 xhr/fetch url，诊断用

  ws.onmessage = async (e) => {
    const m = JSON.parse(e.data);
    if (m.id && pending.has(m.id)) {
      pending.get(m.id)(m);
      pending.delete(m.id);
      return;
    }
    if (m.method === 'Network.responseReceived') {
      const { url, status, mimeType } = m.params.response;
      const rid = m.params.requestId;
      const sid = m.sessionId;
      if (/aweme\/detail/.test(url)) {
        try {
          const body = await send('Network.getResponseBody', { requestId: rid }, sid);
          const raw = body.result?.body || '';
          const txt = body.result?.base64Encoded
            ? Buffer.from(raw, 'base64').toString('utf8') : raw;
          hits.push({ url, status, len: txt.length, txt });
          console.log(`[hit] ${status} ${url.slice(0, 120)} body=${txt.length}B`);
        } catch (err) {
          console.log('[warn] getResponseBody 失败', err.message);
        }
      } else if (/aweme\/v1\/web|passport/.test(url)) {
        seen.push(`${status} ${url.slice(0, 140)}`);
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
    userAgent: UA, acceptLanguage: 'zh-CN,zh;q=0.9', platform: 'Win32',
  }, sessionId);
  await send('Page.addScriptToEvaluateOnNewDocument', {
    source: `Object.defineProperty(navigator,'webdriver',{get:()=>undefined});
             Object.defineProperty(navigator,'languages',{get:()=>['zh-CN','zh']});`,
  }, sessionId);

  const target = `https://www.douyin.com/video/${AID}`;
  // 直接进作品页容易被判定为爬虫（返回空 body + verify 流程）。
  // 先在首页把 __ac_signature / UIFID 养出来，再进详情页。
  console.log('[warmup] https://www.douyin.com/');
  await send('Page.navigate', { url: 'https://www.douyin.com/' }, sessionId);
  await sleep(3500 + Math.floor(Math.random() * 1500));

  console.log('[nav]', target);
  await send('Page.navigate', { url: target }, sessionId);

  // 最多等 25 秒，拿到非空 detail 就提前结束
  for (let i = 0; i < 50; i++) {
    if (hits.some((h) => h.len > 1000)) break;
    await sleep(500);
  }

  const st = await send('Runtime.evaluate', {
    expression: `JSON.stringify({t: document.title, u: location.href, cookies: document.cookie.slice(0,400)})`,
    returnByValue: true,
  }, sessionId);
  console.log('[page]', st.result?.result?.value?.slice(0, 500));

  const good = hits.filter((h) => h.len > 1000);
  if (!good.length) {
    console.log(`[fail] 没拿到有效 detail（命中 ${hits.length} 次，均空）`);
    console.log(seen.slice(-12).join('\n'));
  } else {
    const body = good[good.length - 1].txt;
    try {
      const o = JSON.parse(body);
      if (!o.aweme_detail) throw new Error('aweme_detail 缺失');
      require('fs').writeFileSync(`detail_${AID}.json`, body);
      console.log(`[saved] detail_${AID}.json (${body.length}B)`);
    } catch (e) {
      console.log('[fail] detail 不是有效 JSON:', e.message, body.slice(0, 200));
      process.exit(1);
    }
  }

  await send('Target.closeTarget', { targetId });
  ws.close();
  process.exit(good.length ? 0 : 1);
})().catch((e) => { console.error('ERR', e); process.exit(2); });
