# SkrepaTunnel

Персональный каскадный VPN (**Mac → Entry VPS (Европа) → Static ISP Exit IPv4**, 100% вне юрисдикции РФ) с нативным macOS-приложением, раздельной маршрутизацией по списку и системным PF Kill Switch.

## Установка на macOS (из GitHub Releases)

Никакого Homebrew, Python или Xcode не требуется — всё (`sing-box`, скрипты и 21 база `.srs`) вшито внутрь приложения:

1. Скачай **`SkrepaTunnel-vX.X.X-arm64.dmg`** со страницы **Releases**.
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
- **Чистый статический ISP IPv4:** зарубежные сервисы всегда видят один и тот же домашний ISP IP (не дата-центр, без капч и блокировок).
- **3 анти-DPI транспорта на Entry VPS:** `Hysteria 2` (UDP + прыжки портов `20000:40000` + Salamander), `AnyTLS` (TCP 443), `VLESS + HTTPUpgrade` через Cloudflare CDN.
- **Whitelist-маршрутизация:** через VPN идут только нужные сайты, приложения и 21 локальная база `.srs` (AI, GitHub, YouTube, Telegram, соцсети, Re:filter), всё остальное идёт напрямую.
- **Нативное macOS-приложение `SkrepaTunnel.app`** (SwiftUI + Menu Bar): живой инспектор соединений с добавлением доменов в 1 клик, редактор правил и серверов, системный **PF Kill Switch** (0 утечек IP и 0 утечек DNS).

## Структура репозитория

- [`DEPLOY_PROMPT.md`](./DEPLOY_PROMPT.md) — пошаговое руководство по покупке серверов/прокси/домена и готовый промпт для автоматического развёртывания каскада с нуля.
- [`server-entry/`](./server-entry/) — скрипты аудита Exit-прокси, базовой настройки и деплоя `sing-box` + `Nginx` + `nftables` на Entry VPS.
- [`client-mac/`](./client-mac/) — правила [`vpn-rules.json`](./client-mac/vpn-rules.json), системный контроллер `skrepa-ctl`, установщик и приёмочные тесты.
- [`app-macos/`](./app-macos/) — исходники `SkrepaTunnel.app`, [`build-app.sh`](./app-macos/build-app.sh) и [`build-release.sh`](./app-macos/build-release.sh) (сборка `.dmg` и `.zip` для GitHub Releases).
- [`examples/`](./examples/) — шаблоны конфигов без секретов.

## Сборка релиза (`.dmg` + `.zip`) из исходников

```bash
brew install sing-box
./client-mac/update-rulesets.sh
./app-macos/build-release.sh 1.0.0
```
Готовые файлы для загрузки в **GitHub Releases** появятся в `app-macos/release/`:
- `SkrepaTunnel-v1.0.0-arm64.dmg`
- `SkrepaTunnel-v1.0.0-arm64.zip`
- `SHA256SUMS.txt`

## Полезные команды

- Аварийный сброс сети (выключает VPN, снимает Kill Switch, возвращает DHCP DNS):
  ```bash
  sudo /usr/local/libexec/skrepa-ctl emergency-off
  ```
- Полное удаление системного помощника и PF-правил:
  ```bash
  sudo /Applications/SkrepaTunnel.app/Contents/Resources/scripts/uninstall-system.sh
  ```
