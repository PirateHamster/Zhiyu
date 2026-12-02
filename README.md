# 知余

知余是一款将账本保存在手机本地的 Android 个人记账应用。支持收支分类、按月统计、账户转账和余额校准。可以导出 CSV，也可以通过 JSON 备份迁移或恢复整个账本。

## 本地运行

项目使用 Flutter 3.50.1、Dart 和 SQLite（Drift）。配置好 Flutter 和 Android SDK，连接 Android 设备或启动模拟器，然后执行：

```sh
cd app
flutter pub get
flutter run
```

修改数据库表定义后，在 `app` 目录执行 `dart run build_runner build` 更新 Drift 生成的代码。

## 构建 Android 安装包

调试包可以用 `flutter build apk --debug` 构建。构建自己的发布版时，准备一个密钥别名为 `zhiyu` 的 PKCS12 签名文件，将 `ZHIYU_SIGNING_FILE` 设为它的本地路径，`ZHIYU_SIGNING_PASSWORD` 设为密钥库和密钥共用的口令，再执行 `flutter build apk --release`。

## 使用许可

允许为非商业目的学习、修改、二次开发和分发本项目。商业使用需另行取得著作权人的书面许可。完整条款见 [LICENSE](LICENSE)。
