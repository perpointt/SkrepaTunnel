# Руководство и промпт для развёртывания каскадного VPN (SkrepaTunnel)

Этот документ содержит:
1. **Пошаговую инструкцию покупок** (Entry VPS, Exit-узел: Static ISP IPv4 или собственный Exit VPS с VLESS + REALITY, домен и Cloudflare) — с точными настройками тарифов и частыми ловушками.
2. **Готовый промпт для ИИ-агента**, который разворачивает весь каскад на сервере и настраивает macOS-клиент с учётом всех реальных проблем ТСПУ, SOCKS5, `sing-box 1.14` и macOS PF.
3. **Мульти-тенантное расширение** — команды и готовые промпты для ИИ-агента, чтобы одной связкой добавлять новые Exit VPS (`VLESS + REALITY`), дополнительные ISP-прокси и изолированных пользователей на существующий Entry VPS.

---

## Часть 1. Что и где купить (Этап 0, бюджет ~\$9/мес)

### Целевая архитектура (100% вне юрисдикции РФ, с поддержкой нескольких выходов)
```text
Клиенты (SkrepaTunnel.app / мобильные клиенты, Whitelist VPN + PF Kill Switch)
   ├── Обычные сайты (банки РФ, Госуслуги, локалка) ──► Напрямую через провайдера
   └── Сайты и приложения из VPN-списка
          ├── [1] Hysteria 2 (UDP Port Hopping 20000:40000 + Salamander)  ──┐
          ├── [2] AnyTLS (TCP 443 + свой домен + сайт-заглушка)           ──┼──► Entry VPS (Литва, ~€3.5/мес)
          └── [3] VLESS + HTTPUpgrade (Cloudflare CDN)                    ──┘           │  (изоляция по auth_user)
                                                                                        ├── owner  ──► Static ISP Exit IPv4 (SOCKS5)
                                                                                        ├── friend ──► Exit VPS #2 (VLESS + REALITY)
                                                                                        └── ...    ──► Любые новые Exit-узлы
```

> **Почему без российских VPS:** российские серверы подпадают под реестр хостингов РКН / «Антифрод 2.0/3.0» и часто ловят троттлинг на зарубежных стыках. Каскад `Литва → Европа Static ISP` даёт пинг ~50 мс и полностью находится вне РФ.

---

### Шаг 1. Подготовь SSH-ключ на Mac
```bash
ls -la ~/.ssh/*.pub
# Если ключа нет:
ssh-keygen -t ed25519 -C "vpn-entry"
pbcopy < ~/.ssh/id_ed25519.pub
```

---

### Шаг 2. Купи Entry VPS в Литве (~€3–3.5/мес)
- **Провайдеры:** [Cherry Servers](https://www.cherryservers.com) (локация `Lithuania / Siauliai`, тариф `Cloud VPS 1`, 1 vCore / 1 GB RAM) или [Time4VPS](https://www.time4vps.com) (`Vilnius`).
- **ОС:** Ubuntu 24.04 LTS или 26.04 LTS.
- При создании добавь свой публичный SSH-ключ (или после создания: `ssh-copy-id -i ~/.ssh/id_ed25519.pub root@<ENTRY_IP>`).
- **Сразу проверь доступность напрямую с твоего РФ-провайдера (без чужих VPN):**
  ```bash
  nc -vz -G 5 <ENTRY_IP> 22
  ```
- *Почему Литва, а не Нидерланды на Entry:* IP многих нидерландских хостеров часто режутся ТСПУ напрямую, а Литва даёт стабильную связность и минимальный пинг до Европы.

---

### Шаг 3. Выбери Exit-узел: Static ISP IPv4 (SOCKS5) ИЛИ собственный Exit VPS (VLESS + REALITY)

Каскад поддерживает оба варианта (и позволяет совмещать их на одном Entry VPS для разных пользователей через `secrets/tenants.json`):

#### Вариант 3А. Static ISP Exit IPv4 в Европе (~\$5.40/мес) — минимум капч, домашний IP

> **Главная ловушка:** НЕ покупай `Rotating Residential` (оплата за ГБ ~\$4–5/ГБ — YouTube/Discord/GitHub сожгут трафик за пару вечеров, и IP постоянно меняется) и НЕ покупай `Datacenter` (капчи и 403 на Reddit, Claude, ChatGPT). Нужен строго **ISP / Static Residential** с оплатой за 1 IP в месяц.

**Рекомендуемый вариант — [IPRoyal](https://iproyal.com) → раздел `ISP Proxies` (Static Residential):**
1. **Location:** `Netherlands` (`Country wide`) или `Germany`.
   - *Почему NL/DE лучше, чем Литва на Exit:* серверы OpenAI, Anthropic, GitHub и Cloudflare всё равно стоят в Амстердаме и Франкфурте — итоговый пинг одинаковый (~50 мс), но в NL/DE самые чистые и широкие пулы ISP IP, и Google/YouTube не подсовывают литовскую локализацию.
2. **Quantity:** `1` proxy, **Duration:** `30 Days` (разовая покупка без автопродления на тест).
3. **Proxy Quality:** обязательно выбери **Premium (`Zero fraud score`, +35%, ~\$5.40 вместо \$4.00)** — на `Standard` (*Mixed fraud score*) часто попадаются грязные IP.
4. **Чекер чистоты (Fraud Score):** выбери **IP Quality Score (IPQS)** — это самый жёсткий чекер; если IP чист в IPQS, он с высокой вероятностью чист и в Scamalytics / Cloudflare / OpenAI. *(Если IPQS нет в наличии — выбирай Scamalytics.)*
5. **Add Extras — ВСЕ 3 галочки оставить СНЯТЫМИ:**
   - `Add extra requirements` — не нужно.
   - `Enable multi-device access` — **не нужно**: к прокси подключается ровно один узел (твой Entry VPS), даже если к VPN потом подключишь Mac и телефон.
   - `Fresh IPs every renewal` — **не нужно**: нам нужен один постоянный IP, который не меняется при продлении.
6. **После покупки:**
   - В личном кабинете переключи формат на **SOCKS5**.
   - *Важно для IPRoyal:* HTTP-прокси висит на порту `12323`, а **SOCKS5 — на порту `12324`** (если панель выдала `12323`, скрипты `check-exit.sh`, `manage-tenants.py` и `deploy-singbox.sh` автоматически используют `12324`).
   - Сохрани данные локально в `secrets/exit-proxy.txt` в формате `host:port:username:password` (`chmod 600`), **в чат пароль не отправляй**.

#### Вариант 3Б. Свой Exit VPS (VLESS + REALITY на `sing-box 1.14`) — полный контроль, UDP и прямой резерв

Подходит, если у тебя или у друга уже есть европейский VPS (Ubuntu 24.04/26.04 или Debian 12, x86_64 или ARM64) и вы хотите ходить через него за Entry VPS:
- **Домен и сертификаты Let's Encrypt на Exit VPS НЕ нужны** — `VLESS + REALITY` (`xtls-rprx-vision`) маскируется под чужой TLS 1.3 сайт (например `www.microsoft.com` или `www.apple.com`).
- Поддерживает и TCP, и **UDP** (звонки, игры), без двойного шифрования поверх HTTPS.
- При открытом `443/tcp` клиент получает **4-ю прямую ссылку** (`Direct → Exit VPS`) в обход Entry VPS на случай техобслуживания Литвы; при необходимости порт `443/tcp` можно жёстко закрыть в UFW только на IP Entry VPS флагом `--lock-to-entry`.
- Перед установкой добавь свой публичный SSH-ключ на Exit VPS (`ssh-copy-id root@<EXIT_IP>`). Развёртывание выполняется одной командой `./server-exit/provision.sh` (см. Часть 3 ниже).

---

### Шаг 4. Купи нейтральный домен (~\$1–5.30/год) + Cloudflare Free (\$0)

> **Ограничения:** НЕ используй российские регистраторы и зоны `.ru`, `.рф`, `.su`, `.by`. НЕ вставляй в имя домена слова `vpn`, `proxy`, `tunnel`, `rkn`, `bypass` — имя видно в SNI и публичных логах сертификатов. Выбирай нейтральное скучное имя или безобидную метафору.

**Где покупать:**
- **Вариант А — [Cloudflare Registrar](https://dash.cloudflare.com)** (нужна зарубежная карта или PayPal):
  - Продаёт по себестоимости без наценки на продление. Лучший вариант: зона **`.uk`** (~\$5.30/год и покупка, и продление) — сразу привязывается к Cloudflare DNS.
  - *Особенность формы Cloudflare для `.uk` (Nominet):*
    - `Registrant type` → `Non-UK Individual (representing self)`.
    - Поле `Organization` обязательно — для физлица просто впиши своё имя и фамилию (`First Last`), на скрытие данных в WHOIS это не влияет.
    - Страну `Russia` указывать можно (личные контакты в WHOIS скрываются).
- **Вариант Б — [Porkbun](https://porkbun.com)** (принимает крипту BTC/ETH/USDC и зарубежные карты, бесплатный WHOIS Privacy):
  - **Минимум цены навсегда:** цифровой `.xyz` из **6–9 цифр** (класс `1.111B`, например `739204.xyz`) — **~\$1/год** и на покупку, и на продление!
  - **Дешёвое слово на 1-й год:** `.xyz`, `.site`, `.online` — ~\$1.5–2 (выключи автопродление, со 2-го года продление ~\$14).
  - После покупки добавь домен в бесплатный Cloudflare (`Add a domain → Free`) и пропиши в Porkbun 2 выданных NS-сервера.

**Настройка DNS и SSL в Cloudflare (тариф Free, \$0):**
1. В **DNS → Records** добавь 2 A-записи на `<ENTRY_IP>`:
   - `Type: A`, `Name: app`, `IPv4: <ENTRY_IP>`, **Proxy status: OFF (`DNS only`, серое облачко)**.
     > *Предупреждение Cloudflare о том, что запись `app` раскрывает origin IP — это НОРМА. Оранжевое облачко на `app` включать нельзя, иначе Hysteria 2 (UDP) и AnyTLS не заработают.*
   - `Type: A`, `Name: edge`, `IPv4: <ENTRY_IP>`, **Proxy status: ON (`Proxied`, оранжевое облачко)**.
2. В **SSL/TLS → Overview** поставь **`Full (strict)`** *(если включён Automatic SSL/TLS → Configure → Custom → `Full (strict)`)*.
3. В **Network** проверь, что включён тумблер **WebSockets**.

---

## Часть 2. Готовый промпт для ИИ-агента (развёртывание с нуля)

Скопируй блок ниже в новый чат с ИИ-агентом, подставив свои значения в секции «Входные данные» (пароль от прокси положи заранее в `secrets/exit-proxy.txt`, в чат его не пиши):

````markdown
Разверни персональный каскадный анти-DPI VPN на базе репозитория SkrepaTunnel (`Mac → Entry VPS → Static ISP Exit IPv4`) и доведи его до проверенного рабочего состояния.

### Входные данные
- Рабочая директория проекта: `<ПУТЬ_К_РЕПОЗИТОРИЮ>`
- Entry VPS: `ssh root@<ENTRY_IP>` (Ubuntu 24.04/26.04 LTS, SSH-ключ уже добавлен)
- Домен прямой (Cloudflare DNS only / серое облачко): `app.<ТВОЙ_ДОМЕН>`
- Домен CDN (Cloudflare Proxied / оранжевое облачко, SSL Full Strict, WebSockets ON): `edge.<ТВОЙ_ДОМЕН>`
- Учётные данные Static ISP Exit-прокси лежат локально в `secrets/exit-proxy.txt` в формате `host:port:user:pass` (НИКОГДА не выводи пароли, UUID и ключи в чат, логи и git!).

### Строгие правила безопасности и работы
1. Все секреты, профили, ключи и сгенерированные конфиги хранить строго в `secrets/` (`chmod 700` на папку, `chmod 600` на файлы, в `.gitignore`). В чат пароли/UUID не печатать.
2. Не ломать интернет на Mac: сначала отладить всё без PF Kill Switch, проверять каждый конфиг через `sing-box check`, а тесты PF Kill Switch (где временно отключается интернет) давать мне на запуск в Терминале.
3. Никаких российских VPS/мостов в схеме не использовать.

### Пошаговый план развёртывания и обязательные технические требования

#### Этап 1. Аудит чистоты Exit Static ISP IP (с Entry VPS)
1. Скопируй `secrets/exit-proxy.txt` во временный `/root/.exit-proxy.cred` (`chmod 600`) и прогони `server-entry/check-exit.sh` на Entry VPS.
2. **Учти нюанс IPRoyal:** если в файле указан порт `12323` (HTTP), обязательно проверь и используй порт **`12324`** (SOCKS5).
3. Подтверди в отчёте (`reports/exit-ip-audit.txt`):
   - `ip-api.com`: `hosting: false`, `proxy: false` (чистый ISP, не дата-центр);
   - `chatgpt.com/cdn-cgi/trace`, `claude.ai/cdn-cgi/trace`, `reddit.com` возвращают HTTP 200;
   - скорость скачивания 10 МБ с Entry VPS.

#### Этап 2. Базовая защита и деплой 3 транспортов на Entry VPS
1. Сгенерируй случайные секреты в `secrets/server-secrets.json` (`anytls_password`, `hy2_password`, `hy2_obfs`, `vless_uuid`, `cdn_path`, `clash_secret`) и профили в `secrets/profiles.json`.
2. Выполни `server-entry/setup-base.sh app.<ТВОЙ_ДОМЕН> edge.<ТВОЙ_ДОМЕН>`:
   - SSH key-only (с предварительной проверкой непустого `/root/.ssh/authorized_keys`), `fail2ban`, `UFW` (`22/tcp`, `80/tcp`, `443/tcp`, `443/udp`, `10445/udp`, `20000:40000/udp`), BBR + 16 МБ UDP-буферы, лимит `journald` 200 МБ, сайт-заглушка и выпуск сертификатов Let's Encrypt на оба домена.
   - *Если HTTP-01 для CDN-домена заблокирован Cloudflare `Always Use HTTPS`, временно переключи SSL в Cloudflare или отключи редирект на 1 минуту, выпусти сертификат и верни `Full (strict)`.*
3. Выполни `server-entry/deploy-singbox.sh app.<ТВОЙ_ДОМЕН> edge.<ТВОЙ_ДОМЕН>`:
   - `sing-box 1.14.x` (`systemd`, `Restart=on-failure`) с 3 входами:
     1. **Hysteria 2** (основной — лучший против ТСПУ РФ): `listen_port: 10445`, `up_mbps: 100`, `down_mbps: 100`, обфускация `salamander`, `masquerade: "http://127.0.0.1:8080"`, persistent `nftables` редирект `UDP { 443, 20000-40000 } -> :10445` на автоопределённый внешний интерфейс. **Критично:** `10445/udp` обязан быть открыт в UFW, потому что `PREROUTING` идёт раньше `INPUT`!
     2. **AnyTLS** (резерв TCP 443): `127.0.0.1:10443` с padding scheme за `Nginx stream` (`ssl_preread` по SNI `app.<ТВОЙ_ДОМЕН>`).
     3. **VLESS + HTTPUpgrade** (аварийный CDN): `127.0.0.1:10444` за `Nginx :8443` (`edge.<ТВОЙ_ДОМЕН>`, проверять `$http_upgrade ~* "^websocket$"` иначе `404`, на клиенте `alpn: ["http/1.1"]`).
   - **Критично по DNS на сервере:** НЕ гоняй `port: 53` через SOCKS5 ISP-прокси (IPRoyal режет/отклоняет 53-й порт с `socks5: request rejected, code=2` и добавляет ~270 мс). Маршрутизируй на сервере: `ip_is_private -> reject`, `port: 53 -> direct-entry` (3 мс в Европе, 0 утечек в РФ), `final -> exit-isp`.
   - Настрой `certbot` deploy-hook для перезагрузки `nginx` и `sing-box`, удали временные файлы секретов с `/root/` и сделай локальный бэкап конфигов сервера в `secrets/entry-backup.tar.gz`.

#### Этап 3. Настройка macOS-клиента (`sing-box 1.14` + SkrepaTunnel.app)
1. Убедись, что установлен `sing-box` (`brew install sing-box`).
2. Скачай все 21 локальную базу `.srs` через `client-mac/update-rulesets.sh`.
   - **Критично:** в конфиге `sing-box` использовать ТОЛЬКО `"type": "local"` для `.srs`! Загрузка 20+ удалённых `.srs` при старте через ISP SOCKS5 бьёт в burst-лимит прокси (`socks5: code=2`).
3. Собери конфиги через `client-mac/build-config.py` (по умолчанию активный профиль — **Hysteria 2 с Port Hopping `20000:40000`**, т.к. фиксированный UDP 443 и длинные TCP-потоки через CDN часто режутся ТСПУ РФ):
   - Не указывать `"detour": "direct"` на direct DNS-сервере (фатальная ошибка в `sing-box 1.14`) и не использовать deprecated `download_detour` / per-rule `strategy` (достаточно верхнеуровневого `dns.strategy: "ipv4_only"`).
   - Порядок правил маршрутизации: `port 53 -> hijack-dns` → `ip_is_private -> direct` → **`network: udp, port: 443 -> reject`** (убирает 300-мс тормоза и утечки QUIC напрямую!) → `sniff (100ms)` → `direct_domain_suffixes -> direct` → ручные VPN-правила (включая `ooklaserver.net` и keyword `speedtest` для speedtest.net) → 21 локальный `rule_set` → `final: direct`.
   - **Direct DNS в РФ:** внешние UDP 53 часто режутся домашними роутерами/провайдерами, а TCP 53 сбрасывается при burst-запросах. Автоопределять DNS локального роутера через `ipconfig getoption <enX> domain_name_server` (работает даже при переопределённом DNS в `networksetup`) и передавать в `--direct-dns` (fallback `dhcp`).
   - **VPN DNS:** `udp://1.1.1.1:53` через `proxy-select` (на Entry VPS уйдёт в `direct-entry` за ~3 мс).
4. Собери `SkrepaTunnel.app` (`./app-macos/build-app.sh`) и сгенерируй ссылки импорта (`python3 ./client-mac/export-links.py` → `secrets/import-links.txt`).
5. Прогони безопасный тест транспортов без TUN (`./client-mac/test-transports.sh`) и убедись, что Hysteria 2 возвращает наш Static ISP IP и открывает ChatGPT/Claude/Reddit.

#### Этап 4. Установка системного помощника и проверка PF Kill Switch
1. Попроси меня выполнить в Терминале одноразовую установку: `sudo ./client-mac/install-system.sh` (создаст группу `_skrepa`, LaunchDaemons, пустой PF anchor `local.skrepatunnel` с выключенным по умолчанию Kill Switch, ограниченный `sudoers` только на `/usr/local/libexec/skrepa-ctl` и скопирует `SkrepaTunnel.app` в `/Applications/`).
2. **Учти нюансы macOS PF в `skrepa-ctl`:**
   - Внутри anchor писать `pass quick on lo0 all` (`set skip` внутри anchor запрещён).
   - Разрешать DHCP (`68->67`), LAN с **`port != 53`** (чтобы при выключенном VPN и включённом Kill Switch не было DNS-утечек на роутер!), `proto { tcp, udp } group _skrepa keep state`, и блокировать только физические интерфейсы `en0..en12, bridge0` (не трогая `utun*`).
   - Включать/выключать PF строго через reference-counted `pfctl -E` / `pfctl -X <token>`, не трогая `com.apple/*`.
   - При проверке готовности Clash API (`127.0.0.1:9090/version`) считать ответом и `200`, и `401` (когда задан `clash_secret`).
3. Дай мне запустить в Терминале `./client-mac/run-acceptance-tests.sh` для полной проверки:
   - VPN ON + KS ON (`exit IP`, `chatgpt.com` 200, `ya.ru` direct, `localhost` жив);
   - VPN OFF + KS ON (0 утечек IP и 0 утечек DNS — с отключённым `trap ERR` на время ожидаемо-заблокированных проверок);
   - 5 холодных перезапусков + 20 свежих подключений — все 20/20 возвращают один и тот же Static ISP IP;
   - KS OFF + VPN OFF — чистый возврат обычного интернета провайдера.
````

---

## Часть 3. Мульти-тенантность: добавление новых Exit VPS и пользователей

Один Entry VPS (Литва) поддерживает неограниченное число изолированных связок `Пользователь → Свой Exit` через маршрутизацию по `auth_user` внутри `sing-box`:
- Реестр всех связок хранится локально в `secrets/tenants.json` (`chmod 600`, шаблон: [`examples/tenants.example.json`](./examples/tenants.example.json)).
- Персональные входные пароли/UUID для каждого тенанта хранятся в `secrets/server-secrets.json` под ключом `users.<tenant_id>` (существующий `owner` сохраняет свои пароли без переимпорта).
- Готовые ссылки для каждого человека экспортируются **раздельно** в `secrets/clients/<tenant_id>-links.txt` (`chmod 600`) — безопасно передавать без риска слить чужие креды.
- В `route.rules` на Entry VPS действует жёсткая изоляция: `auth_user: [<id>] -> exit-<id>`, а любой нематченный трафик с inbound-ов получает `action: "reject"`.

### Быстрые команды с Mac (без агента)

**1. Добавить новый Exit VPS (VLESS + REALITY):**
```bash
# На чистый Ubuntu/Debian VPS (включает hardening + UFW + BBR + sing-box VLESS REALITY):
./server-exit/provision.sh <tenant_id> root@<EXIT_VPS_IP> --name "Friend VPS"

# Если на VPS уже работают другие сервисы (syncthing/боты/сайты) и нельзя трогать SSH/fail2ban:
./server-exit/provision.sh <tenant_id> root@<EXIT_VPS_IP> --name "Friend VPS" --skip-hardening

# Если нужно закрыть порт 443 на Exit VPS в UFW строго под IP Entry VPS (без прямого входа):
./server-exit/provision.sh <tenant_id> root@<EXIT_VPS_IP> --name "Friend VPS" --lock-to-entry

# Применить на Entry VPS (атомарный рестарт с автооткатом), обновить бэкап,
# выгрузить secrets/clients/<tenant_id>-links.txt и прогнать non-TUN тест всех маршрутов:
./server-entry/sync.sh --test
```

**2. Добавить ещё один Static ISP SOCKS5-прокси:**
```bash
# Сохрани креды нового прокси в secrets/exit-<tenant_id>.txt (host:port:user:pass, chmod 600)
python3 ./server-entry/manage-tenants.py upsert-socks \
  --id <tenant_id> --name "Friend ISP" --cred-file secrets/exit-<tenant_id>.txt
./server-entry/sync.sh --test
```

**3. Управление существующими тенантами:**
```bash
# Посмотреть список всех тенантов (без секретов)
python3 ./server-entry/manage-tenants.py list

# Временно отключить / включить пользователя (после этого обязательно sync.sh)
python3 ./server-entry/manage-tenants.py set-enabled --id <tenant_id> --state off
./server-entry/sync.sh

# Прогнать безопасный non-TUN тест всех тенантов и их скоростей (сеть Mac и PF не трогаются)
./server-entry/test-tenants.sh --speed
```

---

### Готовый промпт #1: добавить нового пользователя со своим Exit VPS (VLESS + REALITY)

Скопируй и вставь в чат с ИИ-агентом, подставив `<tenant_id>`, `<DISPLAY_NAME>` и `<EXIT_VPS_IP>`:

````markdown
Добавь нового изолированного пользователя на существующий Entry VPS в проекте SkrepaTunnel (`<Пользователь> → Entry VPS (Литва) → его Exit VPS на VLESS + REALITY`) без поломки текущих пользователей и без изменения сетевых настроек моего Mac.

### Входные данные
- Рабочая директория проекта: `<ПУТЬ_К_РЕПОЗИТОРИЮ>`
- Идентификатор тенанта (`tenant_id`, латиница/цифры): `<tenant_id>`
- Отображаемое имя профиля: `<DISPLAY_NAME>`
- Новый Exit VPS: `ssh root@<EXIT_VPS_IP>` (SSH-ключ уже добавлен)
- Что делать со старым VPN на новом Exit VPS (если стоит): `<снести старый VPN / чистый сервер>`
- Закрывать ли порт 443 на Exit VPS строго на IP Entry VPS (`--lock-to-entry`): `<нет (оставить прямой резерв) / да>`

### Строгие правила безопасности
1. НЕ трогай сетевые настройки моего Mac, системный VPN (`skrepa-ctl`), TUN и PF Kill Switch — тестируй всё только через не-TUN локальный `server-entry/test-tenants.sh`.
2. НЕ печатай пароли, UUID, приватные ключи и готовые ссылки в чат, логи и git — всё храни строго в `secrets/` (`chmod 700/600`).
3. НЕ ломай существующих тенантов (`owner` и остальных) — их пароли/UUID в `secrets/server-secrets.json` обязаны остаться прежними.

### Порядок действий
1. Подключись по SSH к `root@<EXIT_VPS_IP>` в режиме read-only и проверь:
   - ОС, архитектуру, `ss -tulpn`, `systemctl list-units`, `docker ps -a`, `ufw status verbose`, `sshd -T` (`PasswordAuthentication`).
   - Выяви **не-VPN сервисы** (веб-серверы, боты, syncthing, базы и т.д.) — их категорически не трогать и НЕ делать `ufw reset`!
   - Если на сервере стоит старый VPN (`x-ui`/`3x-ui`, `xray`, `amnezia`, `wireguard`, `outline`), аккуратно останови и удали только его службы, файлы и лишние правила UFW, освободив `443/tcp`.
   - Проверь с Exit VPS TLS 1.3 + HTTP/2 пинг до `www.microsoft.com`, `www.apple.com`, `www.cloudflare.com` и выбери лучший SNI.
2. Запусти `./server-exit/provision.sh <tenant_id> root@<EXIT_VPS_IP> --name "<DISPLAY_NAME>" --sni <SNI>` (добавь `--skip-hardening`, если на сервере есть чужие сервисы или включён `PasswordAuthentication yes`, чтобы не закрыть владельцу доступ; добавь `--lock-to-entry`, если нужен режим «только через Entry»).
3. Запусти `./server-entry/sync.sh --test`:
   - Атомарно обновит `/etc/sing-box/config.json` на Entry VPS с проверкой `sing-box check` и автооткатом при сбое.
   - Обновит бэкап `secrets/entry-backup.tar.gz`.
   - Выгрузит персональные ссылки в `secrets/clients/<tenant_id>-links.txt`.
   - Проверит через изолированный non-TUN тест, что `owner` и `<tenant_id>` выходят строго под своими разными Exit IP и открывают `chatgpt.com`, `claude.ai`, `reddit.com` с HTTP 200.
4. Отчитайся о результатах (выходные IP каждого тенанта, какие сервисы на Exit VPS сохранены, путь к файлу ссылок для передачи пользователю).
````

---

### Готовый промпт #2: добавить нового пользователя со своим Static ISP SOCKS5-прокси

````markdown
Добавь нового изолированного пользователя с выделенным Static ISP SOCKS5-прокси на существующий Entry VPS в проекте SkrepaTunnel (`<Пользователь> → Entry VPS → его Static ISP IPv4`).

### Входные данные
- Рабочая директория проекта: `<ПУТЬ_К_РЕПОЗИТОРИЮ>`
- Идентификатор тенанта: `<tenant_id>`
- Отображаемое имя профиля: `<DISPLAY_NAME>`
- Креды нового прокси уже лежат локально в `secrets/exit-<tenant_id>.txt` (`host:port:user:pass`, `chmod 600`; в чат их не печатать!).

### Порядок действий
1. НЕ трогай сетевые настройки Mac, системный VPN и PF Kill Switch. НЕ печатай секреты в чат.
2. Проверь чистоту нового прокси с Entry VPS (аналогично `server-entry/check-exit.sh`: `ip-api.com` `hosting: false`, `proxy: false`, `chatgpt.com`, `claude.ai`, `reddit.com` HTTP 200, скорость 10 МБ; учти порт `12324` для IPRoyal SOCKS5).
3. Зарегистрируй тенанта: `python3 ./server-entry/manage-tenants.py upsert-socks --id <tenant_id> --name "<DISPLAY_NAME>" --cred-file secrets/exit-<tenant_id>.txt`.
4. Примени и проверь: `./server-entry/sync.sh --test` (убедись, что у `owner` и `<tenant_id>` разные выходные IP и оба работают по всем 3 транспортам).
5. Сообщи путь к `secrets/clients/<tenant_id>-links.txt` для импорта в `SkrepaTunnel.app`.
````

---

### Готовый промпт #3: отключить пользователя или ротировать его ключи

````markdown
Выполни ротацию/отключение тенанта `<tenant_id>` на Entry VPS в проекте SkrepaTunnel без затрагивания остальных пользователей и без изменения сети Mac:
- Для отключения: `python3 ./server-entry/manage-tenants.py set-enabled --id <tenant_id> --state off && ./server-entry/sync.sh --test`.
- Для ротации ключей на Exit VPS: `./server-exit/provision.sh <tenant_id> root@<EXIT_VPS_IP> --name "<DISPLAY_NAME>" --force-rotate` (плюс `--skip-hardening` при необходимости), затем `./server-entry/sync.sh --test`.
- Для ротации входных паролей на Entry VPS: удали блок `users.<tenant_id>` из `secrets/server-secrets.json` (не трогая остальных пользователей), затем запусти `./server-entry/sync.sh --test` и передай пользователю обновлённый `secrets/clients/<tenant_id>-links.txt`.
````
