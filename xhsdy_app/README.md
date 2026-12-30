# 下载器（xhsdy_tool）

抖音 / 小红书 链接解析下载的 Flutter 工程，完整的项目说明见仓库根目录的 [README](../README.md)。

```bash
flutter pub get
flutter run                      # 调试
flutter test                     # 16 条单元 / 组件测试
flutter build apk --release      # 出包（Android）
```

发布签名：在 `android/key.properties` 里配置 `storePassword / keyPassword / keyAlias / storeFile`，
模板见 [`android/key.properties.example`](android/key.properties.example)。未配置时沿用 Flutter 默认 debug 签名。

> 签名文件和 `key.properties` 已被 `.gitignore` 排除，请勿提交到仓库。
