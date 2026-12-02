<p align="center">
  <img src="app/assets/branding/zhiyu.png" width="88" height="88" alt="知余应用图标">
</p>

<h1 align="center">知余</h1>

<p align="center">一本保存在手机里的个人账本。记下每天的收支，看看钱花到了哪里、各个账户还剩多少。</p>

<p align="center">
  <strong><a href="https://github.com/PirateHamster/Zhiyu/releases/latest/download/Zhiyu.apk">⬇ 下载 Android 安装包（APK）</a></strong>
  &nbsp; · &nbsp;
  <a href="https://github.com/PirateHamster/Zhiyu/releases/latest">版本说明</a>
</p>

在安卓手机上点上方链接，下载完成后打开 `Zhiyu.apk` 即可安装。已安装官方 1.1.1 的用户可直接选择「更新」，保留原有账本。

## 界面一览

| 账单 · 这个月还剩多少 | 统计 · 哪一类花得最多 | 资产 · 各个账户有多少 |
| :---: | :---: | :---: |
| [![账单页，展示本月结余及按日期排列的收支流水](media/screenshots/ledger.png)](media/screenshots/ledger.png) | [![统计页，展示支出分类占比、金额和笔数](media/screenshots/statistics.png)](media/screenshots/statistics.png) | [![资产页，展示总资产、半年趋势和账户余额](media/screenshots/assets.png)](media/screenshots/assets.png) |

截图取自 Android 版 1.1.2，金额和流水均为示例数据。点图可查看大图。

## 怎么用

- **记下收支**　点底部「＋」，输入金额、选择分类，也可以补记日期和备注。账单按天排列，点一笔就能修改。
- **查一笔钱花在哪**　在「统计」选择本周、月度、本年或自定义区间。点支出分类或趋势柱，可以回到组成这笔金额的流水。
- **核对账户余额**　在「资产」添加银行卡、钱包或现金账户。账户间转账会同时更新两边的余额，余额校准可记录与实际金额的差额。
- **备份或换手机**　在「设置」导出 JSON 备份，在新手机上选择「恢复账本」。如果想用 Excel 或 WPS 整理流水，可以导出 CSV。

## 本地开发

项目使用 Flutter 3.50.1、Dart 和 SQLite（Drift）。配置好 Flutter 和 Android SDK，连接 Android 设备或启动模拟器，然后执行：

```sh
cd app
flutter pub get
flutter run
```

修改数据库表定义后，在 `app` 目录执行 `dart run build_runner build` 更新 Drift 生成的代码。

### 构建自己的安装包

调试包可以用 `flutter build apk --debug` 构建。构建自己的发布版时，准备一个密钥别名为 `zhiyu` 的 PKCS12 签名文件，将 `ZHIYU_SIGNING_FILE` 设为它的本地路径，`ZHIYU_SIGNING_PASSWORD` 设为密钥库和密钥共用的口令，再执行 `flutter build apk --release`。

## 使用许可

允许为非商业目的学习、修改、二次开发和分发本项目。商业使用需另行取得著作权人的书面许可。完整条款见 [LICENSE](LICENSE)。
