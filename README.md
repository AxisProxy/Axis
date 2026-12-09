<p align="center">
  <img src=".github/assets/banner.png" alt="Axis">
</p>

<p align="center">
  <strong>English</strong> · <a href="README.ru.md">Русский</a> · <a href="README.zh.md">中文</a>
</p>

<h3 align="center">A lightweight cross-platform proxy client for Windows & Android (8.0+) built with Flutter, powered by the Mihomo (Clash Meta) core.</h3>

<p align="center">
  <img src=".github/assets/screenshot.png" alt="Axis Home Screen">
</p>

<p align="center">
  <a href="https://github.com/AxisProxy/Axis/releases/latest"><strong>Download Latest Release</strong></a> · <a href="https://github.com/AxisProxy/Axis/releases">All Releases</a>
</p>

## Features
- **Windows & Android:**
  - **Windows:** System Proxy, Local Proxy (`127.0.0.1:2080`), and TUN mode (via optional `AxisService` without repeated UAC prompts).
  - **Android (8.0+):** Isolated `:vpn` `VpnService` (`hev-socks5-tunnel`) that stays alive in background when swiped from Recents, Quick Settings Tile, and notification **Disconnect** action.
- **Split Tunneling:** Per-app **Bypass** / **Only selected** picker on Android, and visual `.exe` process picker (`PROCESS-NAME` rules) on Windows.
- **Profiles, Scripts & QR:** Subscriptions, Mihomo selectors, custom DNS/routing rules, Clash Verge-compatible JS extension scripts (`main(config, profileName)`), and built-in Android QR code scanner.
- **Live Monitor & Stability:** Real-time `/connections` & `/logs` WebSocket monitor, soft core auto-restart on unexpected exits, and TCP/ICMP/proxy ping with search, sorting, and favorites.
- **Material 3 Expressive UI:** Light/Dark/System themes, Windows DWM & Android 12+ Monet wallpaper accent colors, Monet launcher icon, vector country flags, and English / Русский / 中文 support.
- **Ready for Daily Use:** Windows tray mode, autostart, start minimized (`-minimized`), portable mode (`-portable`), and in-app auto-updater for both Windows (`.zip`) and Android (`.apk` with background download notification).

## Build & Run

Requires [Flutter](https://docs.flutter.dev/get-started/install). For Windows: Visual Studio C++ Desktop workload. For Android: Android SDK (API 26+) & JDK 17+.

```bash
git clone https://github.com/AxisProxy/Axis.git
cd Axis
flutter pub get
```

Run or build:

```powershell
# Windows
flutter run -d windows
.\scripts\build_release.ps1

# Android
flutter run
flutter build apk --release
```

## Contributing
Contributions, issues, and pull requests are always welcome! Feel free to open an issue or submit a PR to improve Axis.
