<p align="center">
  <img src=".github/assets/banner.png" alt="Axis">
</p>

<p align="center">
  <a href="README.md">English</a> · <strong>Русский</strong> · <a href="README.zh.md">中文</a>
</p>

<h3 align="center">Лёгкий кроссплатформенный прокси-клиент для Windows и Android (8.0+) на Flutter и ядре Mihomo (Clash Meta).</h3>

<p align="center">
  <img src=".github/assets/screenshot.png" alt="Главный экран Axis">
</p>

<p align="center">
  <a href="https://github.com/AxisProxy/Axis/releases/latest"><strong>Скачать последний релиз</strong></a> · <a href="https://github.com/AxisProxy/Axis/releases">Все релизы</a>
</p>

## Возможности
- **Windows и Android:**
  - **Windows:** Системный прокси, локальный прокси (`127.0.0.1:2080`) и TUN-режим (через службу `AxisService` без постоянных запросов UAC).
  - **Android (8.0+):** Изолированный `:vpn` сервис `VpnService` (`hev-socks5-tunnel`), продолжающий работу в фоне даже после смахивания приложения из недавних, плитка в шторке быстрых настроек (Quick Settings Tile) и кнопка **Disconnect** в уведомлении.
- **Split Tunneling:** Выбор приложений с иконками на Android (**Исключить** / **Только выбранные**) и визуальный выбор `.exe` процессов (`PROCESS-NAME`) на Windows.
- **Профили, скрипты и QR:** Подписки, селекторы Mihomo, свой DNS и правила маршрутизации, JS-скрипты расширения профиля как в Clash Verge (`main(config, profileName)`), а также встроенный сканер QR-кодов на Android.
- **Мониторинг и надёжность:** Живой монитор соединений и логов (`/connections`, `/logs`), мягкий авто-перезапуск ядра при сбоях, проверка задержки (TCP, ICMP, через прокси), поиск, сортировка и избранное.
- **Интерфейс Material 3 Expressive:** Светлая/тёмная/системная тема, акцентный цвет Windows DWM и системный акцент Monet на Android 12+, адаптивная/Monet-иконка, векторные флаги стран, перевод на English / Русский / 中文.
- **Автообновление и удобство:** Работа в трее на Windows, автозапуск, старт свёрнутым (`-minimized`), портативный режим (`-portable`) и встроенный апдейтер для Windows (`.zip`) и Android (`.apk` с фоновой загрузкой в уведомлениях).

## Сборка и запуск

Потребуется [Flutter](https://docs.flutter.dev/get-started/install). Для Windows — Visual Studio с компонентом C++ Desktop; для Android — Android SDK (API 26+) и JDK 17+.

```bash
git clone https://github.com/AxisProxy/Axis.git
cd Axis
flutter pub get
```

Запуск и релизная сборка:

```powershell
# Windows
flutter run -d windows
.\scripts\build_release.ps1

# Android
flutter run
flutter build apk --release
```

## Участие в разработке
Любые идеи, баг-репорты и Pull Request'ы только приветствуются! Если нашли ошибку, сообщите в Issues.

## Лицензия и сторонние компоненты

Axis распространяется под лицензией [GNU General Public License v3.0](LICENSE).

Проект включает или использует следующее ПО и ресурсы с открытым исходным кодом:

- [Mihomo (MetaCubeX)](https://github.com/MetaCubeX/mihomo) — GPL-3.0 (бинарники прокси-ядра)
- [MetaCubeX/meta-rules-dat](https://github.com/MetaCubeX/meta-rules-dat) — GPL-3.0 (`geoip.dat`, `geosite.dat`, `country.mmdb`)
- [hev-socks5-tunnel](https://github.com/heiher/hev-socks5-tunnel) — MIT (TUN-to-SOCKS5 туннель для Android)
- [ZXing Android Embedded](https://github.com/journeyapps/zxing-android-embedded) — Apache-2.0 (сканер QR-кодов на Android)
- [QuickJS](https://bellard.org/quickjs/) (через [`flutter_js`](https://pub.dev/packages/flutter_js)) — MIT (JavaScript-движок для скриптов профиля)
- [Flutter](https://flutter.dev) и [Material Icons](https://fonts.google.com/icons) — BSD-3-Clause / Apache-2.0
- [Roboto Flex](https://fonts.google.com/specimen/Roboto+Flex) (SIL OFL 1.1) и [Roboto Mono](https://fonts.google.com/specimen/Roboto+Mono) (Apache-2.0)
- [flag-icons](https://github.com/lipis/flag-icons) (через [`country_flags`](https://pub.dev/packages/country_flags)) — MIT
- Прочие пакеты Flutter/Dart (`google_fonts`, `http`, `material_ui`, `package_info_plus`, `path`, `path_provider`, `qr_flutter`, `url_launcher` — BSD-3-Clause; `country_flags`, `flutter_colorpicker`, `flutter_js`, `system_tray`, `yaml` — MIT)
