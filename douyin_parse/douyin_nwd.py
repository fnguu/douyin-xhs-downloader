#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
抖音无水印下载（参考 jiji262/douyin-downloader 的解析思路，精简单条实现）

链路：
  1. v.douyin.com 短链 -> 302 -> /share/video/<aweme_id>/
  2. 向 ttwid.bytedance.com 申请 ttwid 设备标识（新版 Argus 风控必需）
  3. 带 ttwid 请求 www.iesdouyin.com 分享页 SSR，解析 _ROUTER_DATA.videoInfoRes
  4. 取 video.play_addr.uri，把带水印的 playwm 线路换成 play 线路
     https://aweme.snssdk.com/aweme/v1/play/?video_id=<uri>&ratio=1080p&line=0
  5. 下载 mp4

用法：
  python douyin_nwd.py "https://v.douyin.com/xxxx/" -o ./out
  python douyin_nwd.py "https://www.douyin.com/video/7xxxxxxxx" -o ./out
"""
import argparse
import json
import os
import re
import shutil
import sys
import urllib.parse

import requests

UA_MOBILE = ("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) "
             "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 "
             "Mobile/15E148 Safari/604.1")
UA_PC = ("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
         "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36")


def new_session() -> requests.Session:
    s = requests.Session()
    s.headers.update({"User-Agent": UA_PC, "Referer": "https://www.douyin.com/"})
    return s


def get_ttwid(s: requests.Session) -> str:
    """向字节 ttwid 服务注册一个设备标识，放进 Cookie。"""
    val = ""
    try:
        r = s.post(
            "https://ttwid.bytedance.com/ttwid/union/register/",
            json={
                "region": "cn", "aid": 1768, "needFid": False,
                "service": "www.ixigua.com",
                "migrate_info": {"ticket": "", "source": "node"},
                "cbUrlProtocol": "https", "union": True,
            },
            timeout=15,
        )
        m = re.search(r"ttwid=([^;]+)", r.headers.get("Set-Cookie", ""))
        val = m.group(1) if m else ""
        if not val:
            for c in s.cookies:
                if c.name == "ttwid":
                    val = c.value
                    break
    except Exception as e:
        print(f"[warn] ttwid 申请失败: {e}", file=sys.stderr)

    # 注册接口下发的域是 .bytedance.com，必须显式复制到抖音域，否则分享页不认
    if val:
        for dom in (".douyin.com", ".iesdouyin.com"):
            s.cookies.set("ttwid", val, domain=dom, path="/")
    return val


def resolve_share_url(url: str, s: requests.Session) -> str:
    """把短链/分享文案解析成最终落地 URL。"""
    m = re.search(r"https?://[^\s\"'，,。]+", url)
    if not m:
        raise SystemExit("没找到链接")
    raw = m.group(0)
    r = s.get(raw, headers={"User-Agent": UA_MOBILE}, allow_redirects=True, timeout=20)
    return r.url


def aweme_id_from(url: str) -> str:
    for pat in (r"/video/(\d+)", r"/note/(\d+)", r"/share/(?:video|note)/(\d+)",
                r"modal_id=(\d+)", r"/(\d{15,})"):
        m = re.search(pat, url)
        if m:
            return m.group(1)
    raise SystemExit(f"无法从链接取 aweme_id: {url}")


def fetch_item(aweme_id: str, s: requests.Session) -> dict:
    """走分享页 SSR（不需要 a_bogus 签名），但必须带 ttwid。"""
    share = (f"https://www.iesdouyin.com/share/video/{aweme_id}/"
             "?region=CN&from_aid=1128&from_ssr=1&app=aweme")
    r = s.get(share, headers={"User-Agent": UA_MOBILE}, timeout=25)
    m = re.search(r"_ROUTER_DATA\s*=\s*(\{.*?\})\s*</script>", r.text, re.S)
    if not m:
        raise SystemExit("分享页没有 _ROUTER_DATA，可能被风控拦截")
    data = json.loads(m.group(1))
    for key, page in (data.get("loaderData") or {}).items():
        if not isinstance(page, dict):
            continue
        res = page.get("videoInfoRes")
        if res and res.get("item_list"):
            return res["item_list"][0]
    raise SystemExit("SSR 数据里没有 item_list（ttwid 可能未生效）")


def image_items(item: dict):
    """图集原图列表：[(index, url, w, h)]
    images[].url_list 带 tplv-dy-lqen-new:1440:2160 缩放模板，
    只有 img_bitrate[].images[].url_list 中以 ~q80.jpeg 结尾的才是原图（实测 2160x3240）。
    签名绑定路径，不能自行改写模板。
    """
    raw = item.get("images") or []
    origin = {}
    gears = sorted((item.get("img_bitrate") or []),
                   key=lambda g: str(g.get("name") or ""))
    for g in gears:
        for i, im in enumerate(g.get("images") or []):
            if i in origin:
                continue
            for u in im.get("url_list") or []:
                if u.split("?")[0].endswith("~q80.jpeg"):
                    origin[i] = u
                    break
    out = []
    for i, im in enumerate(raw):
        u = origin.get(i) or ((im.get("url_list") or [None])[0])
        if u:
            out.append((i, u, im.get("width"), im.get("height")))
    return out


def pick_uri(item: dict) -> str:
    v = item.get("video") or {}
    for key in ("play_addr", "play_addr_h264", "play_addr_265"):
        addr = v.get(key) or {}
        if addr.get("uri"):
            return addr["uri"]
    raise SystemExit("作品里没有 play_addr，可能是图集或已下架")


def noplay_url(uri: str, ratio: str = "1080p") -> str:
    """playwm(带水印) -> play(无水印)。

    ratio=default 是原画通道：服务端直接 302 到 tos-cn-v-* 原始上传桶，
    与「其他档位」走的是两个存储桶，不是同一文件的不同码率。
    """
    r = "default" if ratio == "origin" else ratio
    return ("https://aweme.snssdk.com/aweme/v1/play/"
            f"?line=0&ratio={r}&video_id={uri}")


def resolve_play_url(uri: str, quality: str = "origin"):
    """请求 play 接口但不跟随 302，拿到真实 CDN 地址与声明体积。

    返回 (cdn_url, content_length)；失败时 cdn_url 为空、length 为 0。
    """
    api = noplay_url(uri, quality)
    try:
        r = requests.get(api, headers={"User-Agent": UA_MOBILE},
                         allow_redirects=False, timeout=20)
        loc = r.headers.get("Location", "")
        if not loc:
            return "", 0
        size = 0
        try:
            h = requests.head(loc, headers={"User-Agent": UA_MOBILE}, timeout=20)
            size = int(h.headers.get("Content-Length") or 0)
        except Exception:
            pass
        return loc, size
    except Exception as e:
        print(f"[warn] 取播放地址失败: {e}", file=sys.stderr)
        return "", 0


def safe_name(s: str, limit: int = 80) -> str:
    # # 在 shell 里是注释符，空格会拆参数，一并换成下划线
    s = re.sub(r'[\\/:*?"<>|#\r\n\t]', "_", s or "")
    s = re.sub(r"\s+", "_", s)
    s = re.sub(r"_{2,}", "_", s)
    s = s.strip().strip("._")
    return (s[:limit] or "douyin")


def mp4_dimensions(path: str):
    """不依赖 ffmpeg，直接读 mp4 tkhd 得到分辨率。"""
    import struct

    def walk(d, off, end):
        out = []
        while off + 8 <= end:
            size = struct.unpack(">I", d[off:off + 4])[0]
            typ = d[off + 4:off + 8].decode("latin1", "ignore")
            hdr = 8
            if size == 1:
                size = struct.unpack(">Q", d[off + 8:off + 16])[0]
                hdr = 16
            if size < 8:
                break
            out.append((typ, off, off + size))
            if typ in ("moov", "trak", "mdia", "minf", "stbl"):
                out += walk(d, off + hdr, min(off + size, end))
            off += size
        return out

    def pick(d, start, end):
        for typ, s, e in walk(d, start, end):
            if typ == "tkhd":
                w = struct.unpack(">I", d[e - 8:e - 4])[0] / 65536
                h = struct.unpack(">I", d[e - 4:e])[0] / 65536
                if w and h:
                    return int(w), int(h)
        return None

    # 小文件 moov 在头部；抖音的原始上传件（几十 MB）普遍把 moov 放在尾部，
    # 只读前 4MB 会漏掉，所以再补读末尾并定位 moov box 起点。
    with open(path, "rb") as f:
        head = f.read(4 << 20)
        got = pick(head, 0, len(head))
        if got:
            return got
        total = os.path.getsize(path)
        tail_len = min(total, 8 << 20)
        f.seek(total - tail_len)
        tail = f.read(tail_len)
    idx = tail.rfind(b"moov")
    if idx >= 4:
        start = idx - 4
        box = struct.unpack(">I", tail[start:start + 4])[0]
        if 8 <= box <= len(tail) - start:
            return pick(tail, start, start + box)
    return None


# ---------------------------------------------------------------------------
# 4K 通道：网页 play 接口匿名最高只给 1080p，2160p 源只出现在
# /aweme/v1/web/aweme/detail/ 的 video.bit_rate 里，而该接口要 a_bogus 签名。
# 签名算法无法手写，因此交给本地真实 Chromium 自己算，再从 CDP 截获响应。
# ---------------------------------------------------------------------------

HERE = os.path.dirname(os.path.abspath(__file__))
BROWSERS = [
    r"C:\Program Files\Google\Chrome\Application\chrome.exe",
    r"C:\Program Files (x86)\Google\Chrome\Application\chrome.exe",
    os.path.join(os.environ.get("LOCALAPPDATA", ""), r"Google\Chrome\Application\chrome.exe"),
    r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
    r"C:\Program Files\Microsoft\Edge\Application\msedge.exe",
]


def find_browser():
    for p in BROWSERS:
        if p and os.path.exists(p):
            return p
    return None


def fetch_detail_via_browser(aid: str, port: int = 9223) -> dict:
    import subprocess
    import tempfile
    import time

    exe = find_browser()
    if not exe:
        raise SystemExit("4K 通道需要本地 Chrome/Edge，没找到。可改用 -q 1080p")
    if not shutil.which("node"):
        raise SystemExit("4K 通道需要 Node.js（cdp_detail.js 用它的内置 WebSocket）")

    # 每次用全新 profile：复用同一 UIFID 连续请求会被判定爬虫，
    # detail 返回空 body 并跳 verify（s_v_web_id=verify_*）。
    import time as _t
    udd = os.path.join(tempfile.gettempdir(), f"dy-cdp-{port}-{int(_t.time() * 1000) % 100000}")
    proc = subprocess.Popen(
        [exe, "--headless=new", "--disable-gpu", "--no-first-run",
         "--disable-features=Translate", f"--remote-debugging-port={port}",
         f"--user-data-dir={udd}", "about:blank"],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )
    try:
        for _ in range(40):                      # 最多等 10s 起浏览器
            try:
                requests.get(f"http://127.0.0.1:{port}/json/version", timeout=1)
                break
            except Exception:
                time.sleep(0.25)
        else:
            raise SystemExit(f"浏览器调试端口 {port} 没起来")

        r = subprocess.run(["node", os.path.join(HERE, "cdp_detail.js"), aid, str(port)],
                           cwd=HERE, timeout=120, capture_output=True, text=True,
                           encoding="utf-8", errors="replace")
        if r.returncode != 0:
            tail = (r.stdout or "")[-800:]
            raise SystemExit("没拿到有效 detail（大概率被风控要求验证码）\n" + tail)
        path = os.path.join(HERE, f"detail_{aid}.json")
        if not os.path.exists(path):
            raise SystemExit("没截到 detail 响应（页面可能被风控拦）")
        raw = json.load(open(path, encoding="utf-8"))
        return raw.get("aweme_detail") or {}
    finally:
        # Chromium 是多进程，terminate 主进程会留下 renderer/gpu 子进程，
        # 必须用 taskkill /T 连子孙一起收，否则残留一堆后台进程。
        proc.terminate()
        try:
            proc.wait(timeout=8)
        except Exception:
            pass
        subprocess.run(["taskkill", "/PID", str(proc.pid), "/T", "/F"],
                       capture_output=True)


def best_bitrate_url(video: dict):
    """按分辨率取最高档，分辨率相同再看码率。返回 (label, url, w, h, size)。"""
    cands = []
    for b in (video.get("bit_rate") or []):
        pa = b.get("play_addr") or {}
        w, h = pa.get("width") or 0, pa.get("height") or 0
        urls = pa.get("url_list") or []
        if not urls or not w:
            continue
        cands.append((w * h, b.get("bit_rate") or 0, b.get("gear_name"),
                      urls[0], w, h, pa.get("data_size") or 0))
    if not cands:
        raise SystemExit("detail 里没有 bit_rate 列表")
    cands.sort(key=lambda x: (x[0], x[1]), reverse=True)
    top = cands[0]
    return top[2], top[3], top[4], top[5], top[6]


NO_REFERER_HOSTS = ("douyinvod.com", "douyincdn.com", "douyinvod.net",
                    "bytecdn.cn", "byteicdn.com")


def referer_for(url: str):
    """抖音视频 CDN 只要带 Referer 就 403（原画/转码都一样），必须不带。"""
    host = urllib.parse.urlsplit(url).hostname or ""
    if any(host.endswith(h) for h in NO_REFERER_HOSTS):
        return None
    if "xhscdn.com" in host or "xiaohongshu.com" in host:
        return "https://www.xiaohongshu.com/"
    return "https://www.douyin.com/"


def download(url: str, path: str, ua: str = UA_PC) -> int:
    got = 0
    headers = {"User-Agent": ua}
    ref = referer_for(url)
    if ref:
        headers["Referer"] = ref
    with requests.get(url, headers=headers, stream=True, timeout=60) as r:
        r.raise_for_status()
        tmp = path + ".part"
        with open(tmp, "wb") as f:
            for chunk in r.iter_content(1 << 16):
                f.write(chunk)
                got += len(chunk)
        os.replace(tmp, path)
    return got


def classify_url(url: str) -> str:
    """判断一条 douyinvod 直链属于原始上传桶还是转码桶。

    抖音把同一作品放在两个存储桶里：
      原始上传  tos-cn-v-xxxx-ce     （只有 App 端接口会下发）
      转码输出  tos-cn-ve-xxxx-ce    （web 接口只会给这个）
    """
    import re
    if "tos-cn-v-" in url and "tos-cn-ve-" not in url:
        kind = "原始上传（未转码）"
    elif "tos-cn-ve-" in url:
        kind = "转码档"
    else:
        kind = "未知桶"
    m = re.search(r"[?&]br=(\d+)", url)
    br = f"  br={m.group(1)}kbps" if m else ""
    return kind + br


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("url", nargs="?", help="分享链接 / 短链 / 作品页 URL")
    ap.add_argument("-o", "--outdir", default=".")
    ap.add_argument("-q", "--quality", default="origin",
                    choices=["origin", "720p", "1080p", "4k"],
                    help="origin=作者上传原件(默认,最大); 720p/1080p=转码; 4k=用浏览器抓转码4K")
    ap.add_argument("--direct", metavar="MP4_URL",
                    help="直接给 douyinvod 直链（如从第三方工具拿到的原片地址），跳过解析")
    ap.add_argument("--name", default="douyin", help="配合 --direct 指定文件名")
    a = ap.parse_args()

    if a.direct:
        os.makedirs(a.outdir, exist_ok=True)
        path = os.path.join(a.outdir, safe_name(a.name) + ".mp4")
        print("[1/2] 直链下载 ...")
        print(f"      类型 {classify_url(a.direct)}")
        got = download(a.direct, path)
        dim = mp4_dimensions(path)
        print(f"[2/2] {path}")
        print(f"      大小 {got / 1048576:.2f} MB"
              + (f"  分辨率 {dim[0]}x{dim[1]}" if dim else ""))
        return path

    if not a.url:
        ap.error("缺少 URL（或用 --direct 给直链）")

    s = new_session()
    print("[1/4] 解析短链 ...")
    landing = resolve_share_url(a.url, s)
    aid = aweme_id_from(landing)
    print(f"      aweme_id = {aid}")

    # ---------- 4K：走浏览器签名接口 ----------
    if a.quality == "4k":
        print("[2/3] 启动本地 Chromium，截获 aweme/detail 签名响应 ...")
        item = fetch_detail_via_browser(aid)
        author = (item.get("author") or {}).get("nickname", "")
        desc = item.get("desc") or ""
        label, url, w, h, size = best_bitrate_url(item.get("video") or {})
        print(f"      作者={author}  最高档={label} {w}x{h}")

        os.makedirs(a.outdir, exist_ok=True)
        name = safe_name(f"{author}_{aid}_{desc}".rstrip("_")) + f"_{h}p.mp4"
        path = os.path.join(a.outdir, name)
        print(f"[3/3] 下载 {w}x{h} 源 ...")
        got = download(url, path)
        dim = mp4_dimensions(path)
        print(f"\n完成: {path}")
        print(f"      大小 {got / 1048576:.2f} MB"
              + (f"  分辨率 {dim[0]}x{dim[1]}" if dim else ""))
        return path

    # ---------- 720p/1080p：分享页 SSR + play 接口 ----------
    print("[2/4] 申请设备 ttwid ...")
    tk = get_ttwid(s)
    print(f"      ttwid = {(tk[:24] + '...') if tk else '未获取到（可能被降级）'}")

    print("[3/4] 拉取作品详情 (SSR) ...")
    item = fetch_item(aid, s)
    author = (item.get("author") or {}).get("nickname", "")
    desc = item.get("desc") or ""
    uri = pick_uri(item)
    dur = item.get("duration") or (item.get("video") or {}).get("duration") or 0
    print(f"      作者={author}  时长={dur / 1000:.1f}s")
    print(f"      描述={desc[:60]}")

    imgs = image_items(item)
    if imgs and int(item.get("aweme_type") or 0) == 2:
        os.makedirs(a.outdir, exist_ok=True)
        base = safe_name(f"{author}_{aid}_{desc}")
        n = len(imgs)
        print(f"[4/4] 图集 {n} 张，逐张下载原图 ...")
        for idx, u, _, _ in imgs:
            name = f"{base}_{idx + 1}.jpg" if n > 1 else f"{base}.jpg"
            path = os.path.join(a.outdir, name)
            got = download(u, path)
            print(f"      [{idx + 1}/{n}] {name}  {got / 1024:.0f} KB")
        print(f"\n完成: {a.outdir}（共 {n} 张原图）")
        return a.outdir

    print(f"      video uri = {uri}")

    os.makedirs(a.outdir, exist_ok=True)

    print(f"[4/4] 解析 {a.quality} 地址 ...")
    cdn, size = resolve_play_url(uri, a.quality)
    quality = a.quality
    if not cdn and a.quality == "origin":
        print("      [降级] 原画档不可用，回落 1080p")
        cdn, size = resolve_play_url(uri, "1080p")
        quality = "1080p"
    if not cdn:
        raise SystemExit("没拿到播放地址（该作品可能无此档位）")

    label = {"origin": "原画", "720p": "720p", "1080p": "1080p"}.get(quality, quality)
    suffix = "_原画" if quality == "origin" else f"_{quality}"
    name = safe_name(f"{author}_{aid}_{desc}".rstrip("_")) + suffix + ".mp4"
    path = os.path.join(a.outdir, name)
    print(f"      类型 {classify_url(cdn)}")
    if size:
        print(f"      服务端声明 {size / 1048576:.2f} MB")

    got = download(cdn, path)

    dim = mp4_dimensions(path)
    print(f"\n完成: {path}")
    print(f"      大小 {got / 1048576:.2f} MB"
          + (f"  分辨率 {dim[0]}x{dim[1]}" if dim else ""))
    return path


if __name__ == "__main__":
    main()
