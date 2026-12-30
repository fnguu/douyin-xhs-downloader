#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
小红书笔记原片下载器（无需登录 / 无需签名）

链路与 NEORUAA/XHS_Downloader_Android（上游 JoeanAmier/XHS-Downloader）一致：
  1. 短链跳转 -> 拿到 note_id + xsec_token
  2. 带 xsec_token 拉网页 HTML，解析 window.__INITIAL_STATE__
  3. 取 note.video.consumer.originVideoKey -> 拼 sns-video-*.xhscdn.com/<key>
     这就是作者上传的原始文件（未转码、无水印）
  4. 若 origin 不可用，回落到 note.video.media.stream 里分辨率最高的一档

用法：
  python xhs_nwd.py "https://xhslink.cn/o/xxxxx" -o ./out
  python xhs_nwd.py "https://www.xiaohongshu.com/explore/<id>?xsec_token=..." -o ./out
"""
import argparse
import json
import os
import re
import sys

import requests

UA_MOBILE = ("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) "
             "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 "
             "Mobile/15E148 Safari/604.1")
UA_PC = ("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
         "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36")

# origin 文件可用的 CDN 域名（qc / v6 这两个只对转码流开放，会 403）
ORIGIN_HOSTS = [
    "sns-video-bd.xhscdn.com",
    "sns-video-hw.xhscdn.com",
    "sns-video-al.xhscdn.com",
]


def new_session() -> requests.Session:
    s = requests.Session()
    s.headers.update({
        "User-Agent": UA_MOBILE,
        "Accept": ("text/html,application/xhtml+xml,application/xml;q=0.9,"
                   "image/avif,image/webp,*/*;q=0.8"),
        "Accept-Language": "zh-CN,zh;q=0.9",
    })
    return s


def safe_name(s: str, limit: int = 70) -> str:
    s = re.sub(r'[\\/:*?"<>|\r\n\t#]', "_", s or "")
    s = re.sub(r"\s+", "_", s).strip("._")
    return s[:limit] or "xhs"


def resolve(url: str, s: requests.Session):
    """短链 -> 落地页 URL + HTML。"""
    r = s.get(url, allow_redirects=True, timeout=25)
    r.raise_for_status()
    r.encoding = "utf-8"
    return r.url, r.text


def parse_state(html: str) -> dict:
    m = re.search(r"window\.__INITIAL_STATE__\s*=\s*(\{.*?\})\s*</script>",
                  html, re.S)
    if not m:
        raise SystemExit("页面里没有 __INITIAL_STATE__（可能被风控或笔记已删）")
    # 小红书的 SSR 直接吐 JS 字面量，里面会有 undefined
    return json.loads(m.group(1).replace("undefined", "null"))


def find_note(state: dict) -> dict:
    data = ((state.get("noteData") or {}).get("data") or {})
    if isinstance(data.get("noteData"), dict) and data["noteData"].get("noteId"):
        return data["noteData"]
    ndm = data.get("noteDetailMap") or {}
    for v in ndm.values():
        if isinstance(v, dict) and isinstance(v.get("note"), dict):
            return v["note"]
    raise SystemExit("没在页面数据里找到笔记（笔记可能仅登录可见）")


def origin_urls(note: dict):
    """由 originVideoKey 还原原片地址。"""
    key = ((note.get("video") or {}).get("consumer") or {}).get("originVideoKey")
    if not key:
        return [], ""
    return [f"https://{h}/{key}" for h in ORIGIN_HOSTS], key


def transcode_urls(note: dict):
    """转码档：按 分辨率 -> 体积 排序，返回 (url, 描述)。"""
    stream = ((note.get("video") or {}).get("media") or {}).get("stream") or {}
    cands = []
    for codec, arr in stream.items():
        for x in (arr or []):
            u = x.get("masterUrl") or (x.get("backupUrls") or [None])[0]
            if not u:
                continue
            cands.append((
                (x.get("width") or 0) * (x.get("height") or 0),
                x.get("size") or 0,
                u,
                f"{codec} {x.get('width')}x{x.get('height')} "
                f"{round((x.get('size') or 0) / 1048576, 2)}MB",
            ))
    cands.sort(reverse=True)
    return [(c[2], c[3]) for c in cands]


def head_len(url: str, s: requests.Session):
    """HEAD 探体积，顺便验证 URL 是否可用。"""
    try:
        r = s.head(url, timeout=20, allow_redirects=True)
        if r.status_code != 200:
            return None, r.status_code
        return int(r.headers.get("Content-Length") or 0), 200
    except Exception:
        return None, 0


def pick_origin(urls, s):
    for u in urls:
        size, code = head_len(u, s)
        if code == 200 and size:
            return u, size
    return None, 0


def download(url: str, path: str, s: requests.Session) -> int:
    got = 0
    tmp = path + ".part"
    with s.get(url, stream=True, timeout=120,
               headers={"User-Agent": UA_PC, "Referer": "https://www.xiaohongshu.com/"}) as r:
        r.raise_for_status()
        with open(tmp, "wb") as f:
            for chunk in r.iter_content(1 << 16):
                f.write(chunk)
                got += len(chunk)
    os.replace(tmp, path)
    return got


def mp4_dimensions(path: str):
    """不依赖 ffmpeg，直接读 tkhd 拿分辨率（兼顾 moov 在尾部的文件）。"""
    import struct

    def walk(d, off, end):
        out = []
        while off + 8 <= end:
            if off + 8 > len(d):
                break
            size = struct.unpack(">I", d[off:off + 4])[0]
            typ = d[off + 4:off + 8].decode("latin1", "ignore")
            hdr = 8
            if size == 1:
                if off + 16 > len(d):
                    break
                size = struct.unpack(">Q", d[off + 8:off + 16])[0]
                hdr = 16
            if size < 8:
                break
            out.append((typ, off, off + size))
            if typ in ("moov", "trak", "mdia", "minf", "stbl"):
                out += walk(d, off + hdr, min(off + size, end))
            off += size
        return out

    with open(path, "rb") as f:
        f.seek(0, os.SEEK_END)
        total = f.tell()

        def read_at(pos, n):
            f.seek(pos)
            return f.read(n)

        head = read_at(0, min(total, 4 << 20))
        boxes = walk(head, 0, len(head))
        if not any(t == "moov" for t, _, _ in boxes) and total > len(head):
            f.seek(max(0, total - (8 << 20)))
            tail_pos = f.tell()
            tail = f.read()
            boxes = walk(tail, 0, len(tail))
            data, base = tail, tail_pos
        else:
            data, base = head, 0
        for typ, s, e in boxes:
            if typ == "tkhd" and e <= len(data):
                w = struct.unpack(">I", data[e - 8:e - 4])[0] / 65536
                h = struct.unpack(">I", data[e - 4:e])[0] / 65536
                if w and h:
                    return int(w), int(h)
    return None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("url", help="分享链接 / 短链（xhslink.com、xhslink.cn）/ 笔记页 URL")
    ap.add_argument("-o", "--outdir", default=".")
    ap.add_argument("--json", action="store_true", help="额外输出笔记元数据 JSON")
    a = ap.parse_args()

    s = new_session()

    print("[1/4] 解析链接 ...")
    landing, html = resolve(a.url, s)
    m = re.search(r"/(?:explore|discovery/item|item)/([0-9a-f]{24})", landing)
    if not m:
        raise SystemExit(f"落地页里没有 note_id：{landing[:160]}")
    nid = m.group(1)
    print(f"      note_id = {nid}")
    if not html or "__INITIAL_STATE__" not in html:
        print("      落地页无数据，重新按 note_id 拉取 ...")
        landing = f"https://www.xiaohongshu.com/explore/{nid}"
        landing, html = resolve(landing, s)

    print("[2/4] 解析笔记数据 ...")
    note = find_note(parse_state(html))
    author = (note.get("user") or {}).get("nickName") or "xhs"
    title = note.get("title") or ""
    desc = (note.get("desc") or "").strip()
    dur = ((note.get("video") or {}).get("capa") or {}).get("duration") or 0
    print(f"      作者 = {author}")
    print(f"      标题 = {title}")
    print(f"      类型 = {note.get('type')}   时长 = {dur}s")

    if note.get("type") != "video":
        raise SystemExit("这条笔记不是视频（图集请另走图片逻辑）")

    print("[3/4] 还原原片地址 ...")
    ours, key = origin_urls(note)
    url, size = pick_origin(ours, s)
    label = "原始上传（未转码）"
    if not url:
        print("      origin 不可用，回落转码档 ...")
        for u, desc_txt in transcode_urls(note):
            sz, code = head_len(u, s)
            if code == 200 and sz:
                url, size, label = u, sz, f"转码档 {desc_txt}"
                break
    if not url:
        raise SystemExit("没拿到任何可用视频地址")
    print(f"      originVideoKey = {key or '(无)'}")
    print(f"      类型 {label}")
    print(f"      服务端声明 {size / 1048576:.2f} MB")

    os.makedirs(a.outdir, exist_ok=True)
    name = safe_name(f"{author}_{nid}_{title}") + ".mp4"
    path = os.path.join(a.outdir, name)

    print("[4/4] 下载 ...")
    got = download(url, path, s)
    dim = mp4_dimensions(path)
    print(f"\n完成: {path}")
    print(f"      大小 {got / 1048576:.2f} MB"
          + (f"  分辨率 {dim[0]}x{dim[1]}" if dim else ""))

    if a.json:
        meta = {
            "note_id": nid, "author": author, "title": title, "desc": desc,
            "type": note.get("type"), "duration": dur, "origin_key": key,
            "url": url, "bytes": got,
            "resolution": list(dim) if dim else None,
            "likes": (note.get("interactInfo") or {}).get("likedCount"),
            "desc_url": landing,
        }
        jp = os.path.join(a.outdir, safe_name(f"{author}_{nid}") + ".json")
        with open(jp, "w", encoding="utf-8") as f:
            json.dump(meta, f, ensure_ascii=False, indent=2)
        print(f"      元数据 {jp}")

    return path


if __name__ == "__main__":
    main()
