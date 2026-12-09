<p align="center">
  <img src=".github/assets/banner.png" alt="Axis">
</p>

<p align="center">
  <a href="README.md">English</a> · <a href="README.ru.md">Русский</a> · <strong>中文</strong>
</p>

<h3 align="center">基于 Flutter 与 Mihomo (Clash Meta) 内核的轻量级 Windows 与 Android (8.0+) 代理客户端。</h3>

<p align="center">
  <img src=".github/assets/screenshot.png" alt="Axis 主界面">
</p>

<p align="center">
  <a href="https://github.com/AxisProxy/Axis/releases/latest"><strong>下载最新版本</strong></a> · <a href="https://github.com/AxisProxy/Axis/releases">所有版本</a>
</p>

## 主要特性
- **Windows 与 Android：**
  - **Windows：** 系统代理、本地代理（`127.0.0.1:2080`）以及 TUN 模式（通过 `AxisService` 后台服务免重复 UAC 启动）。
  - **Android (8.0+)：** 独立 `:vpn` 进程运行的 `VpnService`（`hev-socks5-tunnel`），划掉后台界面仍保持连接；支持快速设置磁贴与通知栏断开按钮。
- **分流 (Split Tunneling)：** Android 端支持按应用绕过或仅选中应用走代理；Windows 端支持可视化选择 `.exe` 进程生成 `PROCESS-NAME` 规则。
- **配置、脚本与二维码：** 支持订阅管理、Mihomo 策略组、自定义 DNS 与路由规则、兼容 Clash Verge 的扩展脚本（`main(config, profileName)`）以及 Android 二维码扫描导入。
- **实时监控与稳定性：** 内置 `/connections` 与 `/logs` 实时监控、内核异常退出自动软重启、TCP/ICMP/代理测速、搜索、排序与收藏。
- **Material 3 Expressive 界面：** 浅色/深色/跟随系统主题、Windows DWM 与 Android 12+ Monet 动态取色、Monet 桌面图标、矢量国旗图标，支持 English / Русский / 中文。
- **完善集成：** Windows 托盘、开机自启、启动最小化（`-minimized`）、便携模式（`-portable`），以及 Windows（`.zip`）与 Android（`.apk` 后台通知栏下载）应用内自动更新。

## 构建与运行

需要安装 [Flutter](https://docs.flutter.dev/get-started/install)。Windows 端需要带有 C++ 桌面开发工作负载的 Visual Studio；Android 端需要 Android SDK (API 26+) 与 JDK 17+。

```bash
git clone https://github.com/AxisProxy/Axis.git
cd Axis
flutter pub get
```

运行与构建：

```powershell
# Windows
flutter run -d windows
.\scripts\build_release.ps1

# Android
flutter run
flutter build apk --release
```

## 参与贡献
非常欢迎任何贡献、建议和 Pull Request！欢迎随时提交 Issue 或发起 PR 来一起完善 Axis。
