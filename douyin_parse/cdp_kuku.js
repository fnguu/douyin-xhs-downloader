// 自动化操作 kukutool 解析页：填链接 -> 点解析 -> 截获 /api/parse 响应 + 页面上出现的直链
// 用法: node cdp_kuku.js "<分享链接>" [port]
const SHARE = process.argv[2];
const PORT = process.argv[3] || 9224;
const BASE = `http://127.0.0.1:${PORT}`;
const UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/156.0.0.0 Safari/537.36';
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

(async () => {
  const ver = await fetch(`${BASE}/json/version`).then((r) => r.json());
  const ws = new WebSocket(ver.webSocketDebuggerUrl);
  await new Promise((res, rej) => { ws.onopen = res; ws.onerror = rej; });

  let seq = 0; const pending = new Map(); const apiHits = []; const reqs = [];
  ws.onmessage = async (e) => {
    const m = JSON.parse(e.data);
    if (m.id && pending.has(m.id)) { pending.get(m.id)(m); pending.delete(m.id); return; }
    if (m.method === 'Network.requestWillBeSent') {
      const { url, postData } = m.params.request;
      if (postData && /douyinvod|byteicdn|download-proxy|more-size/i.test(url + postData)) {
        reqs.push({ url, postData });
      }
    }
    if (m.method === 'Network.responseReceived') {
      const { url } = m.params.response;
      // 注意：/api/parse-entitlement-status 也含 "parse"，不能只匹配前缀
      if (/\/api\/parse(\?|$)/.test(url) || /\/api\/more-size/.test(url)) {
        try {
          const b = await send('Network.getResponseBody', { requestId: m.params.requestId }, m.sessionId);
          const raw = b.result?.body || '';
          const txt = b.result?.base64Encoded ? Buffer.from(raw, 'base64').toString('utf8') : raw;
          apiHits.push({ url, txt });
          console.log(`[api] ${url.replace(BASE, '').slice(0, 60)} -> ${txt.length}B`);
        } catch (err) { console.log('[warn] body 取失败', err.message); }
      }
    }
  };
  const send = (method, params = {}, sessionId) => new Promise((res) => {
    const id = ++seq; pending.set(id, res);
    ws.send(JSON.stringify({ id, method, params, ...(sessionId ? { sessionId } : {}) }));
  });

  const { result: { targetId } } = await send('Target.createTarget', { url: 'about:blank' });
  const { result: { sessionId } } = await send('Target.attachToTarget', { targetId, flatten: true });
  await send('Page.enable', {}, sessionId);
  await send('Network.enable', {}, sessionId);
  await send('Runtime.enable', {}, sessionId);
  await send('Emulation.setUserAgentOverride', { userAgent: UA, acceptLanguage: 'zh-CN,zh;q=0.9', platform: 'Win32' }, sessionId);
  // 下载地址只存在于按钮 onClick 的闭包里，DOM/props 都读不到；
  // 但「复制」按钮最终会调 clipboard.writeText(url)，钩住它就能拿到明文。
  await send('Page.addScriptToEvaluateOnNewDocument', {
    source: `
      window.__clip = [];
      try {
        const c = navigator.clipboard;
        if (c && c.writeText) {
          const orig = c.writeText.bind(c);
          c.writeText = (t) => { window.__clip.push(String(t)); return Promise.resolve(); };
        }
      } catch (e) {}
      try {
        const origExec = document.execCommand.bind(document);
        document.execCommand = function (cmd, ...rest) {
          if (String(cmd).toLowerCase() === 'copy') {
            const t = String(document.getSelection ? document.getSelection() : '');
            if (t) window.__clip.push(t);
          }
          return origExec(cmd, ...rest);
        };
      } catch (e) {}
      Object.defineProperty(navigator, 'webdriver', { get: () => undefined });
    `,
  }, sessionId);
  // 别真把文件下下来（我们只要地址），同时避免下载中途打断后续操作
  try { await send('Browser.setDownloadBehavior', { behavior: 'deny' }); } catch (e) {}

  console.log('[open] kukutool');
  await send('Page.navigate', { url: 'https://dy.kukutool.com/' }, sessionId);
  // 等输入框真的挂上（限流时页面可能迟迟不渲染），别硬等固定时长
  let ready = false;
  for (let i = 0; i < 25; i++) {
    await sleep(1000);
    const r = await send('Runtime.evaluate', {
      expression: `!!document.querySelector('input[type=text]')`, returnByValue: true,
    }, sessionId);
    if (r.result?.result?.value) { ready = true; console.log(`[ready] ${i + 1}s`); break; }
  }
  if (!ready) { console.log('[fail] 页面没渲染出输入框（限流/被墙）'); process.exit(1); }
  await sleep(2500);

  const fill = `(() => {
    const el = document.querySelector('input[type=text]');
    if (!el) return 'no-input';
    const setter = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value').set;
    setter.call(el, ${JSON.stringify(SHARE)});
    el.dispatchEvent(new Event('input', { bubbles: true }));
    el.dispatchEvent(new Event('change', { bubbles: true }));
    return 'filled:' + el.value.slice(0, 60);
  })()`;
  console.log('[fill]', (await send('Runtime.evaluate', { expression: fill, returnByValue: true }, sessionId)).result?.result?.value);
  await sleep(800);

  const click = `(() => {
    const b = [...document.querySelectorAll('button')].find(x => /开始解析|解析|Parse/i.test(x.innerText||''));
    if (!b) return 'no-button';
    b.click(); return 'clicked:' + (b.innerText||'').trim();
  })()`;
  console.log('[click]', (await send('Runtime.evaluate', { expression: click, returnByValue: true }, sessionId)).result?.result?.value);

  // 等解析结果（最多 70s），期间打印状态便于判断是否卡在验证码
  const isParseHit = (h) => /\/api\/parse(\?|$)/.test(h.url) && h.txt.length > 200;
  for (let i = 0; i < 70; i++) {
    await sleep(1000);
    if (apiHits.some(isParseHit)) { console.log('[ok] 收到 parse 响应'); break; }
    if (i > 0 && i % 12 === 0) {
      const s = await send('Runtime.evaluate', {
        expression: `(()=>{const b=document.body.innerText.replace(/\\s+/g,' ');
          const cap=[...document.querySelectorAll('iframe')].map(f=>f.src).filter(s=>/turnstile|captcha|challenge/i.test(s));
          return (b.match(/处理中|解析中|验证|失败|错误|稍后/g)||[]).join(',')+' | iframe:'+cap.length})()`,
        returnByValue: true,
      }, sessionId);
      console.log(`[wait ${i}s]`, s.result?.result?.value);
    }
  }

  // 解析成功后，点「超高清HD」把真实地址逼出来 —— 下载地址藏在 onClick 闭包里，
  // DOM 和 props 都读不到，只能让它自己发请求然后截 postData。
  if (apiHits.some(isParseHit)) {
    // 结果区是 React 异步渲染的，收到响应时按钮往往还没挂上，必须轮询等
    let hdReady = false;
    for (let i = 0; i < 18; i++) {
      const r = await send('Runtime.evaluate', {
        expression: `!![...document.querySelectorAll('button')].find(b => /超高清/.test(b.innerText || ''))`,
        returnByValue: true,
      }, sessionId);
      if (r.result?.result?.value) { hdReady = true; console.log(`[hd] 按钮已出现 (${i + 1}s)`); break; }
      await sleep(1000);
    }
    if (hdReady) {
      const clickHd = `(() => {
        const hd = [...document.querySelectorAll('button')].find(b => /超高清/.test(b.innerText || ''));
        hd.click(); return 'clicked-hd';
      })()`;
      const r = await send('Runtime.evaluate', { expression: clickHd, returnByValue: true }, sessionId);
      console.log('[hd]', r.result?.result?.value);

      // 等 HD 弹窗渲染出来（弹窗里 4 行档位，每行带「复制」）
      let rows = 0;
      for (let i = 0; i < 15; i++) {
        await sleep(1000);
        const c = await send('Runtime.evaluate', {
          expression: `[...document.querySelectorAll('button')].filter(b=>/复制/.test(b.innerText||'')).length`,
          returnByValue: true,
        }, sessionId);
        rows = c.result?.result?.value || 0;
        if (rows > 0) { console.log(`[hd] 弹窗就绪，${rows} 个复制按钮 (${i + 1}s)`); break; }
      }

      // 逐个点「复制」，把 4 条地址全部截下来
      if (rows > 0) {
        for (let i = 0; i < rows; i++) {
          const clickCopy = `(() => {
            const bs = [...document.querySelectorAll('button')].filter(b=>/复制/.test(b.innerText||''));
            if (!bs[${i}]) return 'miss';
            bs[${i}].click(); return 'ok';
          })()`;
          await send('Runtime.evaluate', { expression: clickCopy, returnByValue: true }, sessionId);
          await sleep(600);
        }
        const got = await send('Runtime.evaluate', {
          expression: `JSON.stringify(window.__clip || [])`, returnByValue: true,
        }, sessionId);
        const clip = got.result?.result?.value || '[]';
        console.log('[clip]', clip.slice(0, 900));
        require('fs').writeFileSync('kuku_clip.json', clip);
      }

      // 「下载无水印视频」走 /api/download-proxy-url，请求体里带真实源地址 ——
      // 这是判断它到底给转码还是原片的唯一可靠依据
      const dl = `(() => {
        const b = [...document.querySelectorAll('button')].find(x => /下载无水印视频|下载\\s*\\d+p/.test((x.innerText||'').replace(/\\n/g,' ')));
        if (!b) return 'no-dl-button';
        b.click(); return 'clicked:' + (b.innerText||'').replace(/\\n/g,' ').slice(0,30);
      })()`;
      const r2 = await send('Runtime.evaluate', { expression: dl, returnByValue: true }, sessionId);
      console.log('[dl]', r2.result?.result?.value);
      await sleep(12000);
    } else {
      console.log('[hd] 没等到超高清按钮');
    }
  }

  const dump = `(() => {
    const html = document.documentElement.outerHTML;
    const urls = [...new Set((html.match(/https:\\/\\/[^\\s"'<>\\\\]+/g) || [])
      .filter(u => /douyinvod|byteicdn|douyinpic|zjcdn/i.test(u)))];
    // 按钮组件的 React props 里通常直接带 sourceUrl / size / quality，
    // 比从 DOM 上找 <a href> 更可靠（下载是 JS 触发的，没有裸链接）
    const props = [...document.querySelectorAll('button')].map(b => {
      const k = Object.keys(b).find(k => k.startsWith('__reactProps'));
      if (!k) return null;
      try { return JSON.stringify(b[k]); } catch (e) { return null; }
    }).filter(Boolean);
    return JSON.stringify({
      plainUrls: urls.slice(0, 20),
      reactProps: props,
      text: document.body.innerText.replace(/\\s+/g, ' ').slice(0, 300),
    }, null, 1);
  })()`;
  const d = await send('Runtime.evaluate', { expression: dump, returnByValue: true }, sessionId);
  const out = d.result?.result?.value || '';
  require('fs').writeFileSync('kuku_dom.json', out);
  const hit = out.match(/https:\/\/[^\s"'\\]+douyinvod[^\s"'\\]*/g) || [];
  console.log(`[page] 明文 douyinvod 链接 ${hit.length} 条，reactProps 已存 kuku_dom.json`);
  [...new Set(hit)].slice(0, 6).forEach((u, i) => console.log(`  ${i + 1}. ${u.slice(0, 150)}`));

  // 顺便截个图，方便确认页面到底给到哪一档
  try {
    const shot = await send('Page.captureScreenshot', { format: 'png' }, sessionId);
    require('fs').writeFileSync('kuku_shot.png', Buffer.from(shot.result.data, 'base64'));
    console.log('[shot] kuku_shot.png');
  } catch (e) { console.log('[warn] 截图失败', e.message); }

  require('fs').writeFileSync('kuku_api.json', JSON.stringify({ apiHits, reqs }, null, 2));
  console.log(`[saved] kuku_api.json (api ${apiHits.length} / req ${reqs.length})`);
  reqs.forEach((q, i) => console.log(`  [req${i}] ${q.url.slice(0, 50)} :: ${(q.postData || '').slice(0, 220)}`));

  await send('Target.closeTarget', { targetId });
  ws.close();
  process.exit(apiHits.length ? 0 : 1);
})().catch((e) => { console.error('ERR', e); process.exit(2); });
