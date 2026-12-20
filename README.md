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

## License & Third-Party Notices

Axis is licensed under the [GNU General Public License v3.0](LICENSE).

This project bundles or relies on the following open-source software and assets:

- [Mihomo (MetaCubeX)](https://github.com/MetaCubeX/mihomo) — GPL-3.0 (proxy core binaries)
- [MetaCubeX/meta-rules-dat](https://github.com/MetaCubeX/meta-rules-dat) — GPL-3.0 (`geoip.dat`, `geosite.dat`, `country.mmdb`)
- [hev-socks5-tunnel](https://github.com/heiher/hev-socks5-tunnel) — MIT (Android TUN-to-SOCKS5 tunnel)
- [ZXing Android Embedded](https://github.com/journeyapps/zxing-android-embedded) — Apache-2.0 (Android QR code scanner)
- [QuickJS](https://bellard.org/quickjs/) (via [`flutter_js`](https://pub.dev/packages/flutter_js)) — MIT (JavaScript engine for profile scripts)
- [Flutter](https://flutter.dev) & [Material Icons](https://fonts.google.com/icons) — BSD-3-Clause / Apache-2.0
- [Roboto Flex](https://fonts.google.com/specimen/Roboto+Flex) (SIL OFL 1.1) & [Roboto Mono](https://fonts.google.com/specimen/Roboto+Mono) (Apache-2.0)
- [flag-icons](https://github.com/lipis/flag-icons) (via [`country_flags`](https://pub.dev/packages/country_flags)) — MIT
- Additional Flutter/Dart packages (`google_fonts`, `http`, `material_ui`, `package_info_plus`, `path`, `path_provider`, `qr_flutter`, `url_launcher` — BSD-3-Clause; `country_flags`, `flutter_colorpicker`, `flutter_js`, `system_tray`, `yaml` — MIT)
