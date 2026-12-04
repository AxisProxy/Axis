<p align="center">
  <img src=".github/assets/banner.png" alt="Axis">
</p>

<p align="center">
  <a href="README.md">English</a> · <a href="README.ru.md">Русский</a> · <strong>中文</strong>
</p>

<h3 align="center">基于 Flutter 与 Mihomo (Clash Meta) 内核的轻量级 Windows 代理客户端。</h3>

<p align="center">
  <img src=".github/assets/screenshot.png" alt="Axis 主界面">
</p>

<p align="center">
  <a href="https://github.com/AxisProxy/Axis/releases/latest">
    <img src=".github/assets/download.svg" alt="下载最新版本" width="220">
  </a>
</p>

## 主要特性
- **三种代理模式：** 系统代理、本地代理（`127.0.0.1:2080`）以及 TUN 模式（支持通过 `AxisService` 后台服务免重复 UAC 启动）。
- **配置与脚本：** 支持订阅管理、Mihomo 策略组、自定义 DNS 与路由规则，以及兼容 Clash Verge 的配置扩展脚本（`main(config, profileName)`）。
- **延迟测速：** 支持 TCP、ICMP 和代理测速，并提供搜索、排序和收藏功能。
- **Material 3 Expressive 界面：** 浅色/深色/跟随系统主题、自定义或跟随 Windows 系统强调色、矢量国旗图标，支持 English / Русский / 中文。
- **桌面端集成：** 托盘最小化、开机自启、启动时最小化（`-minimized`）、便携模式（`-portable`）、单实例保护以及内置 GitHub Releases 自动更新。

## 构建与运行

需要安装 [Flutter](https://docs.flutter.dev/get-started/install) 以及带有 C++ 桌面开发工作负载的 Visual Studio。

```bash
git clone https://github.com/AxisProxy/Axis.git
cd Axis
flutter pub get
flutter run -d windows
```

构建 Release 版本并打包为 `.zip`：

```powershell
.\scripts\build_release.ps1
```

## 参与贡献
非常欢迎任何贡献、建议和 Pull Request！欢迎随时提交 Issue 或发起 PR 来一起完善 Axis。

