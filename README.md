# 抖音小红书下载器

Android 端 Flutter 应用：粘贴抖音 / 小红书分享链接，解析并保存**原画无水印视频**和**图集原图**。
解析全部在手机本地完成，直连平台公开接口，没有服务端、不需要登录、不上传任何数据。

> 当前版本 **v1.3.1**（versionCode 5），支持 Android 7.0+（minSdk 24，targetSdk 36）。

## 功能特性

- **抖音**
  - 视频：原画档（`ratio=default`，落到原始上传桶 `tos-cn-v-*`，可到 4K / 40MB+），
    同时列出 `1440p / 1080p / 720p / 540p` 转码档，各自标注入小，任选一档保存
  - 图集：每张原图都取自带签名的 `~q80.jpeg` 直链（2160×3240 级别），不是被压缩的 webp 模板
  - 列表缩略图用 1440 宽 webp，加载快；下载时才用原图
- **小红书**
  - 视频：原片（`originVideoKey` → `sns-video-*.xhscdn.com`）
  - 图集：全尺寸 JPG（`sns-img-bd.xhscdn.com/<fileId>?imageView2/format/jpg`），
    bd / hw / ci 三个镜像自动重试；列表缩略图取 `H5_PRV` 小图
- **图集逐张管理**：每张图单独成卡片，可单张保存、查看大图、复制直链，也可一键「全部保存」
- **批量解析**：一次粘贴多条链接，批量解析、批量保存
- **保存目录可自定义**：默认公共 `Download` 文件夹，可在设置里改成任意子目录（最多 3 层，如 `Download/抖音/视频`）
- **文件命名可自定义**：模板 + 占位符，实时预览
- **解析历史**：本机保存最近 200 条记录（清空需二次确认）
- **运行日志**：解析 / 下载 / 保存全链路埋点，可只看异常、复制全部、导出到 Download，排障直接发日志
- **Material 3** 界面，首页 / 历史 / 工具 / 设置 四个标签页

## 下载安装

到 [Releases](https://github.com/fnguu/douyin-xhs-downloader/releases) 下载 APK：

| 文件 | 适用 |
|---|---|
| `XiaZaiQi-<版本>-universal.apk` | 通用包，拿不准就选它 |
| `XiaZaiQi-<版本>-arm64-v8a.apk` | 现代 64 位手机（体积最小） |
| `XiaZaiQi-<版本>-armeabi-v7a.apk` | 老的 32 位设备 |

## 使用说明

1. 在抖音 / 小红书里点「分享 → 复制链接」，回到 App 点「粘贴」，再点「解析」
2. 详情页里：视频区选清晰度后点「保存视频」；图集区可逐张「保存这张」或「全部保存」
3. 保存完成后底部会提示落地位置与文件名；「设置 → 诊断 → 运行日志」可查看全过程

### 文件命名

默认 `上传时间_文案`，例如 `2026-11-15_02-39-27_天狼星.mp4`。
在「设置 → 文件命名」里可改成预设（仅文案 / 作者_文案 / 时间_作者_文案 / 平台_时间_文案 / 日期_文案）
或自定义模板：

| 占位符 | 含义 |
|---|---|
| `{time}` | 上传时间 `2026-11-15_02-39-27`（本地时区） |
| `{date}` | 日期 `2026-11-15` |
| `{caption}` | 作品文案（去掉 `#` 与文件名非法字符，最长 60 字） |
| `{author}` | 作者昵称 |
| `{platform}` | 平台：抖音 / 小红书 |
| `{id}` | 作品 ID |
| `{index}` | 图集序号（从 1 起）；模板里不写时，多图自动追加 `_1 _2 …` |

### 保存目录

公共 `Download` 文件夹下的子目录可任意指定（最多 3 层），走 `MediaStore.Downloads`，免存储权限。
Android 10 以下直接写入 `/sdcard/Download/<子目录>`。若 MediaStore 写入失败会回落保存到相册「HiviTool」。

## 解析原理（实测结论）

| 环节 | 做法 |
|---|---|
| 抖音短链 | 跟随 302 拿 `aweme_id` → 向 `ttwid.bytedance.com` 申请 `ttwid` → 请求 `iesdouyin` 分享页 SSR，读 `_ROUTER_DATA` |
| 抖音原画 | `video.play_addr.uri` 拼 `aweme.snssdk.com/aweme/v1/play/?line=0&ratio=default&video_id=<uri>`，**不跟随 302**，取 `Location` 即原始上传桶直链；其余档位同法换 `ratio` |
| 抖音图集 | `images[].url_list` 只有缩放模板，真原图在 `img_bitrate[].images[].url_list` 里以 `~q80.jpeg` 结尾的自带签名直链（手改模板必 403）；图集作品的 `play_addr.uri` 是背景音乐，要跳过档位探测 |
| 抖音下载 | **视频 CDN（`*.douyinvod.com` 等）不能带 Referer，带了就 403**；UA 无所谓 |
| 小红书 | 短链落地页 → `note_id` → 网页 `__INITIAL_STATE__`（把 `undefined` 换成 `null` 再解析）→ `video.consumer.originVideoKey` 拼 `sns-video-bd.xhscdn.com/<key>` |
| 小红书图集 | `imageList` 对象里的 `fileId` 走 `sns-img-bd.xhscdn.com/<fileId>?imageView2/format/jpg` 拿全尺寸 JPG；**不能去掉 `!h5_1080jpg` 后缀直接当原图**（`sns-webpic-qc` 无后缀一律 403） |
| 小红书下载 | 图片 CDN 必须带 `Referer: https://www.xiaohongshu.com/`，带抖音 Referer 必 403；缩略图用 `infoList` 的 `H5_PRV` |
| 请求头总原则 | 视频 CDN 不带 Referer；图片按域名带对应站点 Referer；陌生域名不带 |

参考实现（Python 命令行版本，同一套逻辑，方便在电脑上验证协议）：
- [`douyin_parse/douyin_nwd.py`](douyin_parse/douyin_nwd.py) —— `python douyin_nwd.py "<分享链接>" -o ./out`
- [`xhs_parse/xhs_nwd.py`](xhs_parse/xhs_nwd.py)

## 从源码构建

环境：Flutter 3.50.0（Dart 3.14）、JDK 17、Android SDK（compileSdk 36）。
Gradle 9.3.1 + AGP 9.1.1 + Kotlin 2.4.20（Flutter 3.50 的最低要求；`app/build.gradle.kts`
用的是 AGP 9 的写法：不应用 `kotlin-android` 插件，用顶层 `kotlin { compilerOptions { jvmTarget } }`）。

```bash
cd xhsdy_app
flutter pub get

# 1) 配置发布签名（可选；不配则沿用 Flutter 默认 debug 签名）
cat > android/key.properties <<'EOF'
storePassword=你的密码
keyPassword=你的密码
keyAlias=你的别名
storeFile=你的.jks（相对 android/app 或绝对路径）
EOF

# 2) 出包
flutter build apk --release --split-per-abi   # 分架构
flutter build apk --release                    # 通用包
# 产物在 build/app/outputs/flutter-apk/
```

测试：

```bash
flutter analyze
flutter test
```

## 目录结构

```
.
├── xhsdy_app/                 # Flutter 工程（应用名「下载器」，包名 com.hivitool.xhsdy_tool）
│   ├── lib/
│   │   ├── main.dart          # 入口 + 底部导航（首页 / 历史 / 工具 / 设置）
│   │   ├── models/
│   │   │   ├── media_item.dart  # 作品与清晰度/图片模型
│   │   │   └── naming.dart      # 命名模板渲染（纯 Dart）
│   │   ├── pages/
│   │   │   ├── home_page.dart       # 输入链接、解析
│   │   │   ├── result_page.dart     # 清晰度列表 / 图集逐张 / 文件卡
│   │   │   ├── batch_page.dart      # 批量解析与保存
│   │   │   ├── history_page.dart    # 解析历史
│   │   │   ├── tools_page.dart      # 批量入口、命名规则说明、清缓存
│   │   │   ├── settings_page.dart   # 保存目录 / 文件命名 / 运行日志 / 清空历史
│   │   │   └── logs_page.dart       # 运行日志查看与导出
│   │   └── services/
│   │       ├── douyin_parser.dart   # 抖音解析
│   │       ├── xhs_parser.dart      # 小红书解析
│   │       ├── downloader.dart      # 下载 + 落盘（含 Referer 规则）
│   │       ├── net.dart             # HTTP 封装与分享页抓取
│   │       ├── app_settings.dart    # 保存目录 / 命名模板持久化
│   │       ├── app_log.dart         # 运行日志
│   │       └── history_store.dart   # 历史记录
│   ├── android/               # 原生保存通道（MainActivity.kt 的 MediaStore 写入）
│   ├── test/                  # 单元 / 组件测试（16 条）
│   └── tool/probe.dart        # 桌面端真接口自测脚本
├── douyin_parse/              # Python 参考脚本 + CDP 抓包辅助脚本
└── xhs_parse/                 # Python 参考脚本
```

## 已知限制

- 平台接口和风控随时可能变化；失效时请先看「运行日志」里的状态码与直链，再对照上面「解析原理」排查
- 分享链接对应的直链有效期有限（通常数小时），过期后重新解析即可
- 小红书部分笔记类型（如商品、合集等）未做适配
- 仅做了 Android 端；解析代码本身是纯 Dart，理论上可移植到桌面，但保存/相册部分未适配

## 参考项目

- [jiji262/douyin-downloader](https://github.com/jiji262/douyin-downloader) —— 抖音解析思路
- [NEORUAA/XHS_Downloader_Android](https://github.com/NEORUAA/XHS_Downloader_Android) —— 小红书解析思路

## 免责声明

本工具仅供个人学习、备份自己的作品或已获授权的素材使用。
请尊重原作者版权，不得用于二次分发、搬运或任何商业用途。
因使用本工具产生的任何纠纷与后果由使用者自行承担。

## License

[MIT](LICENSE)
