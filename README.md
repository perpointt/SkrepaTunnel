# SkrepaTunnel

Персональный каскадный VPN (**macOS / Windows → Entry VPS (Европа) → Static ISP Exit IPv4 / Exit VPS**, 100% вне юрисдикции РФ) с нативными приложениями для macOS и Windows, раздельной маршрутизацией по списку и системным Kill Switch.

Все готовые сборки публикуются прямо в папке [`releases/`](./releases/) репозитория (без GitHub Releases).

## Установка на Windows (x64)

Никакого Go, Python или дополнительных драйверов не требуется — всё (`sing-box.exe`, `wintun.dll`, встроенный WebView2 UI и 21 база `.srs`) вшито в стандартный установщик:

1. Скачай **`SkrepaTunnel-vX.X.X-windows-amd64-setup.exe`** из папки [`releases/`](./releases/).
2. Запусти установщик — выбери папку установки (по умолчанию `C:\Program Files\SkrepaTunnel`) и нужные ярлыки (папка в меню «Пуск» и ярлык на рабочем столе опциональны).
3. Запусти **SkrepaTunnel** → нажми **«Настроить систему»** (подтверди окно UAC Windows — права администратора нужны для виртуального адаптера Wintun и Windows Firewall Kill Switch).
4. Перейди во вкладку **«Серверы»** → нажми **«Импорт по ссылке»** (`hy2://`, `vless://`, `anytls://`) или добавь сервер вручную → нажми **«Включить VPN»**!

Удаляется стандартно через «Приложения и возможности» Windows (при удалении VPN и Kill Switch автоматически выключаются).  
Закрытие окна сворачивает приложение в системный трей (рядом с часами), VPN продолжает работать. Полный выход — через правый клик по иконке в трее → **«Выйти»**.  
Данные и профили хранятся локально в `%APPDATA%\SkrepaTunnel\`.

## Установка на macOS (Apple Silicon)

Никакого Homebrew, Python или Xcode не требуется — всё (`sing-box`, скрипты и 21 база `.srs`) вшито внутрь приложения:

1. Скачай **`SkrepaTunnel-vX.X.X-macos-arm64.dmg`** из папки [`releases/`](./releases/).
2. Открой `.dmg` и перетащи **`SkrepaTunnel.app`** в папку **`Applications`**.
3. Так как сборка не подписана платным Apple Developer ID, при первом запуске macOS может показать предупреждение Gatekeeper. Чтобы разрешить запуск, выполни один раз в Терминале:
   ```bash
   xattr -cr /Applications/SkrepaTunnel.app
   ```
   *(или открой «Системные настройки → Конфиденциальность и безопасность → Всё равно открыть»).*
4. Запусти **SkrepaTunnel** из `Applications` → нажми кнопку **«Настроить систему»** (введи пароль Mac один раз в системном окне).
5. Перейди во вкладку **«Серверы»** → нажми **«Импорт по ссылке»** (`hy2://`, `vless://`, `anytls://`) или добавь сервер вручную → нажми **«Включить VPN»**!

Данные и профили каждого пользователя хранятся локально в `~/Library/Application Support/SkrepaTunnel/`.

## Возможности
- **Чистый статический ISP IPv4 или свой Exit VPS (VLESS + REALITY):** зарубежные сервисы видят стабильный европейский IP (домашний ISP без капч или собственный выделенный Exit VPS).
- **Мульти-тенантный Entry VPS (изоляция по `auth_user`):** один Entry VPS (Литва) может обслуживать сразу несколько пользователей/выходов — каждый тенант со своими паролями/UUID маршрутизируется строго в свой Exit (`owner → Static ISP`, `friend → Exit VPS`, …), без доступа к чужому выходу и с отдельными файлами ссылок `secrets/clients/<id>-links.txt`.
- **3 анти-DPI транспорта на Entry VPS:** `Hysteria 2` (UDP + прыжки портов `20000:40000` + Salamander), `AnyTLS` (TCP 443), `VLESS + HTTPUpgrade` через Cloudflare CDN.
- **Whitelist-маршрутизация:** через VPN идут только нужные сайты, IP-адреса, приложения и 21 локальная база `.srs` (AI, GitHub, YouTube, Telegram, соцсети, Re:filter), всё остальное идёт напрямую.
- **Нативные клиенты для macOS и Windows:**
  - macOS: `SkrepaTunnel.app` (SwiftUI + Menu Bar + системный **PF Kill Switch**).
  - Windows: `SkrepaTunnel.exe` (Go + WebView2 + системный трей + **Windows Firewall Kill Switch** + `wintun.dll`).
  - В обеих версиях: живой инспектор соединений с добавлением доменов/IP в 1 клик, редактор правил и серверов, импорт URI, проверка внешнего IP и диагностика серверов.

## Структура репозитория

- [`releases/`](./releases/) — готовые сборки для macOS и Windows + `SHA256SUMS.txt` (коммитятся и пушатся прямо в репозиторий).
- [`app-macos/`](./app-macos/) — исходники `SkrepaTunnel.app` (SwiftUI), [`build-app.sh`](./app-macos/build-app.sh) и [`build-release.sh`](./app-macos/build-release.sh).
- [`app-windows/`](./app-windows/) — исходники `SkrepaTunnel.exe` (Go + WebView2 + Win32 Tray), [`build-app.sh`](./app-windows/build-app.sh) и [`build-release.sh`](./app-windows/build-release.sh) (кросс-компиляция с Mac без Windows).
- [`DEPLOY_PROMPT.md`](./DEPLOY_PROMPT.md) — пошаговое руководство по покупке серверов/прокси/домена и готовые промпты для развёртывания каскада с нуля и добавления новых Exit VPS / пользователей.
- [`server-entry/`](./server-entry/) — скрипты аудита Exit-прокси, базовой настройки и мульти-тенантного деплоя Entry VPS (`deploy-singbox.sh`, `sync.sh`, `manage-tenants.py`, `test-tenants.sh`).
- [`server-exit/`](./server-exit/) — развёртывание Exit VPS на `sing-box` (`VLESS + REALITY`) одной командой с Mac (`provision.sh`, `setup-exit-reality.sh`).
- [`client-mac/`](./client-mac/) — правила [`vpn-rules.json`](./client-mac/vpn-rules.json), системный контроллер `skrepa-ctl`, установщик и приёмочные тесты.
- [`examples/`](./examples/) — шаблоны конфигов без секретов (`tenants.example.json`, `server-secrets.example.json`, `profiles.example.json`, `infra.example.env`).

## Добавление нового Exit VPS / пользователя (2 команды с Mac)

```bash
# 1. Развернуть VLESS + REALITY на новом Exit VPS и записать в secrets/tenants.json
./server-exit/provision.sh friend root@<EXIT_VPS_IP> --name "Friend VPS"

# 2. Атомарно обновить Entry VPS, выгрузить secrets/clients/friend-links.txt и проверить изоляцию
./server-entry/sync.sh --test
```

Подробные инструкции (включая подключение второго Static ISP SOCKS5-прокси, `--skip-hardening` для серверов с другими сервисами, `--lock-to-entry` и готовые промпты для ИИ-агента) — в [`DEPLOY_PROMPT.md`](./DEPLOY_PROMPT.md).

## Сборка релизов в папку `releases/` (с Mac)

```bash
# Обновить 21 базу .srs (опционально)
./client-mac/update-rulesets.sh

# Собрать macOS релиз -> releases/SkrepaTunnel-v1.0.0-macos-arm64.{dmg,zip}
./app-macos/build-release.sh 1.0.0

# Собрать Windows релиз -> releases/SkrepaTunnel-v1.0.0-windows-amd64-setup.exe
./app-windows/build-release.sh 1.0.0

# Закоммитить и запушить папку releases/
git add releases/ && git commit -m "release: v1.0.0" && git push
```

## Полезные команды (аварийный сброс сети)

- **Windows:** запусти `emergency-reset.bat` от имени администратора (лежит рядом с `SkrepaTunnel.exe`) или выполни в терминале администратора:
  ```bat
  SkrepaTunnel.exe --emergency-off
  ```
- **macOS:**
  ```bash
  sudo /usr/local/libexec/skrepa-ctl emergency-off
  ```
- Полное удаление системного помощника на macOS:
  ```bash
  sudo /Applications/SkrepaTunnel.app/Contents/Resources/scripts/uninstall-system.sh
  ```
