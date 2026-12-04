<p align="center">
  <img src=".github/assets/banner.png" alt="Axis">
</p>

<p align="center">
  <a href="README.md">English</a> · <strong>Русский</strong> · <a href="README.zh.md">中文</a>
</p>

<h3 align="center">Лёгкий прокси-клиент для Windows на Flutter и ядре Mihomo (Clash Meta).</h3>

<p align="center">
  <img src=".github/assets/screenshot.png" alt="Главный экран Axis">
</p>

<p align="center">
  <a href="https://github.com/AxisProxy/Axis/releases/latest">
    <img src=".github/assets/download.svg" alt="Скачать" width="220">
  </a>
</p>

## Возможности
- **Режимы работы:** Системный прокси, локальный прокси (`127.0.0.1:2080`) и TUN-режим (через службу `AxisService` без постоянных запросов UAC).
- **Профили и скрипты:** Подписки, селекторы Mihomo, свой DNS и правила маршрутизации, а также JS-скрипты расширения профиля как в Clash Verge (`main(config, profileName)`).
- **Пинг серверов:** Проверка задержки через TCP, ICMP или прокси, поиск, сортировка и избранное.
- **Интерфейс Material 3 Expressive:** Светлая/тёмная/системная тема, акцентный цвет или цвет Windows, векторные флаги стран, перевод на English / Русский / 中文.
- **Удобство на Windows:** Работа в трее, автозапуск, старт свёрнутым (`-minimized`), портативный режим (`-portable`), защита от второго окна и встроенное обновление через GitHub Releases.

## Сборка и запуск

Потребуются [Flutter](https://docs.flutter.dev/get-started/install) и Visual Studio с компонентом C++ для Windows.

```bash
git clone https://github.com/AxisProxy/Axis.git
cd Axis
flutter pub get
flutter run -d windows
```

Релизная сборка и упаковка в `.zip`:

```powershell
.\scripts\build_release.ps1
```

## Участие в разработке
Любые идеи, баг-репорты и Pull Request'ы только приветствуются! Если нашли ошибку, сообщите в Issues

