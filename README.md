<p align="center">
  <img src=".github/assets/banner.png" alt="Axis">
</p>

<p align="center">
  <strong>English</strong> · <a href="README.ru.md">Русский</a> · <a href="README.zh.md">中文</a>
</p>

<h3 align="center">A lightweight Windows proxy client built with Flutter, powered by the Mihomo (Clash Meta) core.</h3>

<p align="center">
  <img src=".github/assets/screenshot.png" alt="Axis Home Screen">
</p>

<p align="center">
  <a href="https://github.com/AxisProxy/Axis/releases/latest">
    <img src=".github/assets/download.svg" alt="Download" width="220">
  </a>
</p>

## Features
- **Proxy Modes:** System Proxy, Local Proxy (`127.0.0.1:2080`), and TUN mode (via optional `AxisService` without repeated UAC prompts).
- **Profiles & Scripts:** Subscriptions, Mihomo selectors, custom DNS/routing rules, and Clash Verge-compatible JS extension scripts (`main(config, profileName)`).
- **Latency Check:** TCP, ICMP, and proxy ping with search, sorting, and favorites.
- **Material 3 Expressive UI:** Light/Dark/System themes, custom or Windows accent colors, vector country flags, and English / Русский / 中文 support.
- **Desktop Ready:** Tray mode, autostart, start minimized (`-minimized`), portable mode (`-portable`), single-instance lock, and built-in GitHub Releases updater.

## Build & Run

Requires [Flutter](https://docs.flutter.dev/get-started/install) and Visual Studio C++ Desktop workload.

```bash
git clone https://github.com/AxisProxy/Axis.git
cd Axis
flutter pub get
flutter run -d windows
```

Release build & zip packaging:

```powershell
.\scripts\build_release.ps1
```

## Contributing
Contributions, issues, and pull requests are always welcome! Feel free to open an issue or submit a PR to improve Axis.

