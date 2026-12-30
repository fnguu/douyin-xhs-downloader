import 'package:flutter_test/flutter_test.dart';

import 'package:xhsdy_tool/services/downloader.dart';

void main() {
  test('抖音视频 CDN 必须不带 Referer（带了就 403）', () {
    const urls = [
      'https://v96-hcc.douyinvod.com/e03f/6b04/video/tos/cn/tos-cn-v-0015c800/o4CEAA/',
      'https://v26-cold.douyinvod.com/a/b/video/tos/cn/x/',
      'https://v11-cold-src.douyinvod.com/a/b/video/tos/cn/x/',
      'https://v3-dy.douyinvod.net/x',
      'https://v5.bytecdn.cn/x',
    ];
    for (final u in urls) {
      expect(Downloader.refererFor(u), isNull, reason: u);
    }
  });

  test('图片与页面类请求按站点带对应 Referer', () {
    expect(Downloader.refererFor('https://p11-sign.douyinpic.com/tos-cn-i/x'),
        'https://www.douyin.com/');
    expect(Downloader.refererFor('https://sns-img-bd.xhscdn.com/1040g008'),
        'https://www.xiaohongshu.com/');
    expect(Downloader.refererFor('https://sns-webpic-qc.xhscdn.com/x'),
        'https://www.xiaohongshu.com/');
    expect(Downloader.refererFor('https://www.iesdouyin.com/share/video/1/'),
        'https://www.douyin.com/');
    // 陌生域名不带，避免把别人家的 CDN 搞成 403
    expect(Downloader.refererFor('https://example.com/a.mp4'), isNull);
  });
}
