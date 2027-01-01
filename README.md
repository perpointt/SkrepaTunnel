# SkrepaTunnel

Персональный каскадный VPN (**Windows / macOS / Ubuntu → Entry VPS (Европа) → Static ISP Exit IPv4 / Exit VPS**, 100% вне юрисдикции РФ) с единым кроссплатформенным приложением, раздельной маршрутизацией по списку, системным Kill Switch и автообновлением через GitHub Releases.

Все готовые установщики публикуются в [**GitHub Releases**](https://github.com/perpointt/SkrepaTunnel/releases/latest) (с проверкой контрольных сумм `SHA256SUMS.txt`).

---

## Установка

### Windows (x64)

Всё (`sing-box.exe`, `wintun.dll`, WebView2 UI и 21 база `.srs`) вшито в стандартный мастер установки:

1. Скачай **`SkrepaTunnel-vX.Y.Z-windows-amd64-setup.exe`** из [GitHub Releases](https://github.com/perpointt/SkrepaTunnel/releases/latest).
2. Запусти установщик — выбери папку установки (`C:\Program Files\SkrepaTunnel`) и нужные ярлыки.
3. Запусти **SkrepaTunnel** → нажми **«Настроить систему»** (подтверди UAC — права администратора нужны для Wintun и Windows Firewall Kill Switch).
4. Перейди во вкладку **«Серверы»** → **«Импорт по ссылке»** (`hy2://`, `vless://`, `anytls://`) → нажми **«Включить VPN»**.

Удаляется через «Приложения и возможности» Windows (VPN и Kill Switch выключаются автоматически). Данные хранятся в `%APPDATA%\SkrepaTunnel\`.

### macOS (Apple Silicon и Intel)

Никакого Homebrew, Python или Xcode не требуется — всё (`sing-box`, хелпер и 21 база `.srs`) внутри приложения:

1. Скачай **`SkrepaTunnel-vX.Y.Z-macos-arm64.dmg`** (для Apple Silicon M1–M4) или **`macos-amd64.dmg`** (для Intel) из [GitHub Releases](https://github.com/perpointt/SkrepaTunnel/releases/latest).
2. Открой `.dmg` и перетащи **`SkrepaTunnel.app`** в папку **`Applications`**.
3. Так как сборка не подписана платным Apple Developer ID, при первом запуске разреши запуск одной командой в Терминале:
   ```bash
   xattr -cr /Applications/SkrepaTunnel.app
   ```
   *(или «Системные настройки → Конфиденциальность и безопасность → Всё равно открыть»).*
4. Запусти **SkrepaTunnel** → нажми **«Настроить систему»** (введи пароль Mac один раз).
5. Добавь сервер во вкладке **«Серверы»** и включи VPN.

Данные хранятся в `~/Library/Application Support/SkrepaTunnel/`.

### Ubuntu / Debian Linux (x64)

Рекомендуемый способ — стандартный `.deb`-пакет (добавляет иконку в меню приложений, системный сервис `systemd` и `nftables` Kill Switch):

1. Скачай **`SkrepaTunnel-vX.Y.Z-linux-amd64.deb`** из [GitHub Releases](https://github.com/perpointt/SkrepaTunnel/releases/latest).
2. Установи двойным кликом в Центре приложений или командой:
   ```bash
   sudo apt install ./SkrepaTunnel-vX.Y.Z-linux-amd64.deb
   ```
3. Открой **SkrepaTunnel** из меню приложений (или командой `skrepatunnel`). Если система ещё не привязана к пользователю, нажми **«Настроить систему»** (введи пароль один раз).
4. Добавь сервер во вкладке **«Серверы»** и включи VPN.

*(Для других дистрибутивов в релизе также есть портативный архив `SkrepaTunnel-vX.Y.Z-linux-amd64.tar.gz`.)*  
Удаление: `sudo apt remove skrepatunnel` (Kill Switch и VPN автоматически отключаются перед удалением). Данные хранятся в `~/.config/skrepatunnel/`.

---

## Возможности

- **Единое приложение для Windows, macOS и Ubuntu:** общая Go-логика + единый WebView UI + нативная иконка в трее / Menu Bar.
- **Автообновление через GitHub Releases:** приложение проверяет новые релизы, сверяет `SHA256SUMS.txt` и запускает установку обновления прямо из интерфейса (**Справка → Обновления**).
- **Системный Kill Switch на каждой ОС:**
  - Windows — `Windows Firewall` + Wintun;
  - macOS — `PF` (`pfctl`) + `LaunchDaemon`;
  - Ubuntu / Linux — атомарная таблица `nftables` (`inet skrepatunnel_ks`, не трогает UFW/Docker) + `systemd`.
- **Чистый статический ISP IPv4 или свой Exit VPS (VLESS + REALITY)** и мульти-тенантный Entry VPS.
- **3 анти-DPI транспорта:** `Hysteria 2` (UDP + прыжки портов `20000:40000` + Salamander), `AnyTLS` (TCP 443), `VLESS + HTTPUpgrade` через CDN.
- **Whitelist-маршрутизация:** через VPN идут только нужные сайты, IP-адреса, приложения и 21 локальная база `.srs`, всё остальное идёт напрямую.

---

## Выпуск новых версий (GitHub Actions)

Пайплайны настроены в [`.github/workflows/`](./.github/workflows/):

- **[`ci.yml`](./.github/workflows/ci.yml)** — автоматически запускается на `push` и `pull_request` в `main`: прогоняет `go test`, проверяет сборку под Linux, Windows и macOS, валидирует shell-скрипты и JSON-конфиги.
- **[`release.yml`](./.github/workflows/release.yml)** — запускается вручную в GitHub (**Actions → Release → Run workflow** на ветке `main`):
  1. Вычисляет следующую версию (`patch` / `minor` / `major` от последнего тега `vX.Y.Z`, либо `custom`).
  2. Прогоняет тесты и скачивает свежую 21 базу `.srs`.
  3. Параллельно собирает установщики:
     - **Windows x64** (`-windows-amd64-setup.exe`, NSIS) на `ubuntu-22.04`;
     - **Linux x64** (`-linux-amd64.deb` + `.tar.gz`) на `ubuntu-22.04`;
     - **macOS Apple Silicon + Intel** (`-macos-arm64.{dmg,zip}`, `-macos-amd64.{dmg,zip}`) на `macos-latest`.
  4. Только если **все** сборки прошли успешно, формирует единый `SHA256SUMS.txt` и создаёт **Draft GitHub Release** (проверяешь установщики и жмёшь **Publish release**).

Локальная сборка (при необходимости):
```bash
# Обновить 21 базу .srs
./client-mac/update-rulesets.sh

# Windows Setup (.exe) — работает на Ubuntu и macOS
./app/scripts/build-windows.sh 1.1.0

# macOS (.dmg + .zip) — на macOS
./app/scripts/build-macos.sh 1.1.0 arm64

# Ubuntu/Debian (.deb + .tar.gz) — на Ubuntu
./app/scripts/build-linux.sh 1.1.0 amd64
```

---

## Структура репозитория

- [`app/`](./app/) — единое кроссплатформенное приложение (Go + встроенный WebView UI + нативные слои Windows/macOS/Linux + сборочные скрипты в [`app/scripts/`](./app/scripts/)).
- [`client-mac/`](./client-mac/) — привилегированный системный хелпер macOS (`skrepa-ctl`, `install-system.sh`), базовые правила `vpn-rules.json` и скрипт обновления `.srs`.
- [`client-linux/`](./client-linux/) — привилегированный системный хелпер Linux (`skrepa-ctl` на `nftables` + `systemd`, `install-system.sh`, `uninstall-system.sh`).
- [`.github/workflows/`](./.github/workflows/) — CI и Release пайплайны GitHub Actions.
- [`server-entry/`](./server-entry/) и [`server-exit/`](./server-exit/) — развёртывание и мульти-тенантное управление Entry/Exit VPS.
- [`DEPLOY_PROMPT.md`](./DEPLOY_PROMPT.md) — руководство и промпты по развёртыванию каскада и добавлению пользователей.
- [`examples/`](./examples/) — шаблоны конфигов без секретов.

---

## Аварийный сброс сети

- **Windows:** запусти `emergency-reset.bat` от имени администратора или `SkrepaTunnel.exe --emergency-off`.
- **macOS:**
  ```bash
  sudo /usr/local/libexec/skrepa-ctl emergency-off
  ```
- **Ubuntu / Linux:**
  ```bash
  sudo /usr/libexec/skrepatunnel/skrepa-ctl emergency-off
  ```
