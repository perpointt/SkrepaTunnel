(() => {
  const TOKEN = window.__SKREPA_TOKEN__ || "";

  const PROTOCOLS = {
    hysteria2: {
      name: "Hysteria 2 (UDP + прыжки портов)",
      badge: "HY2",
      desc: "Быстрый UDP-протокол со сменой портов. Лучше всего обходит блокировки.",
    },
    anytls: {
      name: "AnyTLS (TCP 443 с паддингом)",
      badge: "AnyTLS",
      desc: "TCP 443 с защитой от анализа пакетов. Запасной вариант, если режут UDP.",
    },
    vless_httpupgrade: {
      name: "VLESS + HTTPUpgrade (CDN)",
      badge: "VLESS CDN",
      desc: "Работает через CDN (Cloudflare). Запасной канал, если заблокируют IP сервера.",
    },
    vless_reality: {
      name: "VLESS + REALITY (TCP 443)",
      badge: "REALITY",
      desc: "VLESS + REALITY на TCP 443. Требует Public Key и Short ID.",
    },
  };

  let state = null;
  let activeTab = "dashboard";
  let rulesSubTab = "domains";
  let rulesDraft = null;
  let rulesDirty = false;
  let rulesSearch = "";
  let connFilter = "all";
  let connSearch = "";
  let connPaused = false;
  let connections = [];
  let logsText = "";
  let toastTimer = null;
  let localBusy = false;

  async function api(path, method = "GET", body = null) {
    const opts = {
      method,
      headers: { "X-Skrepa-Token": TOKEN },
    };
    if (body !== null) {
      opts.headers["Content-Type"] = "application/json";
      opts.body = JSON.stringify(body);
    }
    const resp = await fetch(path, opts);
    const data = await resp.json().catch(() => ({}));
    if (!resp.ok) {
      if (data.state) applySnapshot(data.state);
      throw new Error(data.error || `HTTP ${resp.status}`);
    }
    if (data.state) applySnapshot(data.state);
    return data;
  }

  function ensureRulesDraft() {
    if (!rulesDraft) {
      rulesDraft = structuredClone(state?.rules || {});
    }
    rulesDraft.vpn_domains ??= [];
    rulesDraft.vpn_domain_suffixes ??= [];
    rulesDraft.vpn_domain_keywords ??= [];
    rulesDraft.vpn_ip_cidrs ??= [];
    rulesDraft.vpn_process_names ??= [];
    rulesDraft.direct_domain_suffixes ??= [];
    rulesDraft.direct_ip_cidrs ??= [];
    rulesDraft.enabled_rule_sets ??= [];
    return rulesDraft;
  }

  function applySnapshot(snap) {
    state = snap;
    // Keep the open Rules editor bound to its active draft across background polls.
    if (!rulesDirty && snap.rules && (activeTab !== "rules" || !rulesDraft)) {
      rulesDraft = structuredClone(snap.rules);
    }
    updateSidebar();
  }

  function showToast(text, isError = false) {
    if (!text) return;
    const el = document.getElementById("toastBanner");
    el.textContent = text;
    el.className = "toast" + (isError ? " error" : "");
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => el.classList.add("hidden"), isError ? 7500 : 4500);
  }

  function esc(s) {
    return String(s ?? "")
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;");
  }

  function formatBytes(n) {
    n = Number(n || 0);
    const units = ["Б", "КБ", "МБ", "ГБ", "ТБ"];
    let i = 0;
    while (n >= 1024 && i < units.length - 1) {
      n /= 1024;
      i++;
    }
    return (i === 0 ? n.toFixed(0) : n.toFixed(1)) + " " + units[i];
  }

  function profileDisplayName(tag) {
    if (tag === "proxy-auto") return "Автовыбор (по пингу)";
    const list = state?.profiles_file?.profiles || [];
    const found = list.find((p) => p.id === tag);
    return found ? found.name : (tag || "—");
  }

  function suggestedRootDomain(host) {
    const clean = String(host || "").trim().toLowerCase().replace(/^\.+/, "").replace(/^www\./, "");
    if (/^\d{1,3}(\.\d{1,3}){3}$/.test(clean) || clean.includes(":")) return clean;
    const parts = clean.split(".").filter(Boolean);
    if (parts.length <= 2) return clean;
    const lastTwo = parts.slice(-2).join(".");
    const twoLevel = new Set(["co.uk", "org.uk", "com.au", "com.br", "co.jp", "com.tr", "com.ua"]);
    if (twoLevel.has(lastTwo) && parts.length >= 3) return parts.slice(-3).join(".");
    return lastTwo;
  }

  function processBasename(p) {
    if (!p) return "система";
    const parts = String(p).split(/[\\/]/);
    return parts[parts.length - 1] || "система";
  }

  function updateSidebar() {
    if (!state) return;
    const plat = state.platform_name || "Desktop";
    document.getElementById("appVersion").textContent = `${plat} · v${state.version || "1.0.0"}`;
    const dot = document.getElementById("sidebarDot");
    const lbl = document.getElementById("sidebarStatus");
    const lock = document.getElementById("sidebarKsLock");
    const ipEl = document.getElementById("sidebarIp");
    const updBtn = document.getElementById("sidebarUpdateBtn");
    const updLbl = document.getElementById("sidebarUpdateLabel");

    const vpn = state.status.vpn_running;
    const ks = state.status.killswitch_enabled;
    dot.className = "status-dot" + (vpn ? " on" : ks ? " ks" : "");
    lbl.textContent = vpn ? "Подключено" : "Отключено";
    lock.classList.toggle("hidden", !ks);

    if (updBtn && updLbl) {
      if (state.update_info?.has_update) {
        updLbl.textContent = `Доступна v${state.update_info.latest_version}`;
        updBtn.classList.remove("hidden");
      } else {
        updBtn.classList.add("hidden");
      }
    }

    if (vpn && state.ip_result?.ip) {
      ipEl.textContent = "IP: " + state.ip_result.ip;
      ipEl.classList.remove("hidden");
    } else {
      ipEl.classList.add("hidden");
    }
  }

  document.getElementById("sidebarUpdateBtn")?.addEventListener("click", () => {
    switchTab("help");
    refreshLogs();
  });

  // Navigation
  document.getElementById("navList").addEventListener("click", (e) => {
    const btn = e.target.closest(".nav-item");
    if (!btn) return;
    const tab = btn.dataset.tab;
    if (tab === activeTab) return;
    switchTab(tab);
    if (tab === "connections" && state?.status?.clash_api_up) refreshConnections();
    if (tab === "help") refreshLogs();
  });

  function switchTab(tab) {
    activeTab = tab;
    if (tab === "rules" && !rulesDirty && state?.rules) {
      rulesDraft = structuredClone(state.rules);
    }
    document.querySelectorAll(".nav-item").forEach((b) => b.classList.toggle("active", b.dataset.tab === tab));
    render();
  }

  function render() {
    if (!state) return;
    const root = document.getElementById("pageContent");
    if (activeTab === "dashboard") renderDashboard(root);
    else if (activeTab === "rules") renderRules(root);
    else if (activeTab === "connections") renderConnections(root);
    else if (activeTab === "servers") renderServers(root);
    else if (activeTab === "help") renderHelp(root);
  }

  // ==================== 1. DASHBOARD ====================
  function renderDashboard(root) {
    const st = state.status;
    const busy = localBusy || state.is_busy;
    const isOn = st.vpn_running;
    const ks = st.killswitch_enabled;
    const blockedByKS = !isOn && ks;
    const profiles = state.profiles_file?.profiles || [];

    const activeName = profileDisplayName(state.active_outbound_tag || state.profiles_file?.default_profile_id);
    const statusTitle = isOn ? "Подключено" : ks ? "Отключено · Kill Switch активен" : "Отключено";
    const statusSub = isOn ? activeName : ks ? "Выход в интернет заблокирован до включения VPN" : "Обычное подключение без VPN";

    let html = `<div class="page-pad"><h1 class="page-title">Подключение</h1>`;

    const plat = state.platform || "windows";
    const fwName = state.firewall_name || "Firewall";

    if (!st.is_admin) {
      const setupDesc = plat === "windows"
        ? "Запросит права администратора Windows (UAC), чтобы управлять сетевым адаптером Wintun и Kill Switch."
        : plat === "darwin"
        ? "Запросит пароль администратора macOS один раз для установки системного помощника (LaunchDaemon + PF Kill Switch)."
        : "Запросит пароль администратора Linux (Polkit) один раз для настройки systemd-службы и nftables Kill Switch.";
      html += `
        <div class="banner orange">
          <div>
            <div class="banner-title">🔧 Нужна быстрая настройка системы</div>
            <div class="banner-sub">${esc(setupDesc)}</div>
          </div>
          <button class="btn btn-orange" id="btnElevate" ${busy ? "disabled" : ""}>
            Настроить систему
          </button>
        </div>`;
    }

    if (!st.singbox_found || (plat === "windows" && !st.wintun_found)) {
      const missingText = plat === "windows"
        ? "Распакуй весь архив или переустанови SkrepaTunnel (нужны <code>bin\\sing-box.exe</code> и <code>bin\\wintun.dll</code>)."
        : "Не найден встроенный бинарник <code>sing-box</code>. Переустанови приложение из последнего релиза.";
      html += `
        <div class="banner red">
          <div>
            <div class="banner-title">⚠️ Не хватает системных файлов SkrepaTunnel</div>
            <div class="banner-sub">${missingText}</div>
          </div>
        </div>`;
    }

    if (profiles.length === 0) {
      html += `
        <div class="banner blue">
          <div>
            <div class="banner-title">🖥️ Серверы ещё не добавлены</div>
            <div class="banner-sub">Добавь свой сервер вручную или вставь готовую ссылку (hy2://, vless://, anytls://).</div>
          </div>
          <button class="btn btn-primary" id="btnGoServers">Добавить сервер</button>
        </div>`;
    }

    html += `
      <div class="card">
        <div class="hero-top">
          <div class="hero-badge ${isOn ? "on" : ks ? "ks" : ""}">
            ${isOn ? "🛡️" : ks ? "🔒" : "🚫"}
          </div>
          <div class="hero-info">
            <div class="hero-title">${esc(statusTitle)}</div>
            <div class="hero-sub">${esc(statusSub)}</div>
          </div>
          <button class="btn btn-hero ${isOn ? "btn-danger" : "btn-primary"}" id="btnToggleVpn" ${busy || !st.is_admin ? "disabled" : ""}>
            ${busy ? '<span class="spinner"></span>' : (isOn ? "⏻" : "▶")}
            ${isOn ? "Выключить VPN" : "Включить VPN"}
          </button>
        </div>
        <div class="divider"></div>
        <div class="meta-row">
          <div class="meta-item">
            <div class="meta-label">Сеть</div>
            <div class="meta-value">${esc(st.active_interface || state.platform_name || "Сеть")} ${st.network_service && st.network_service !== st.active_interface ? "(" + esc(st.network_service) + ")" : ""}</div>
          </div>
          <div class="meta-item">
            <div class="meta-label">DNS роутера</div>
            <div class="meta-value">${esc(st.direct_dns || "авто")}</div>
          </div>
          <div class="meta-item">
            <div class="meta-label">Режим</div>
            <div class="meta-value">Только сайты из списка</div>
          </div>
        </div>
        ${blockedByKS ? `<div class="ks-warn-strip">🔒 Интернет заблокирован Kill Switch. Включи VPN или отключи Kill Switch ниже.</div>` : ""}
      </div>`;

    // Server Selector Card
    html += `
      <div class="card">
        <div class="card-head">
          <div class="card-title">🔀 Сервер</div>
          ${st.clash_api_up ? '<span class="hint-green">Переключается на лету</span>' : ""}
        </div>`;
    if (st.clash_api_up && state.available_outbounds?.length) {
      html += `<select id="outboundSelect" style="width:100%;max-width:440px;">
        ${state.available_outbounds.map((tag) => `<option value="${esc(tag)}" ${tag === state.active_outbound_tag ? "selected" : ""}>${esc(profileDisplayName(tag))}</option>`).join("")}
      </select>`;
    } else {
      html += `<div class="hint-muted">Основной: <strong style="color:var(--text)">${esc(profileDisplayName(state.profiles_file?.default_profile_id))}</strong></div>`;
    }
    html += `</div>`;

    // Exit IP Card
    const ip = state.ip_result;
    html += `
      <div class="card">
        <div class="card-head">
          <div class="card-title">🌍 Внешний IP</div>
          <button class="btn btn-sm" id="btnCheckIp" ${state.checking_ip ? "disabled" : ""}>
            ${state.checking_ip ? '<span class="spinner"></span> Проверяем…' : "↻ Проверить IP"}
          </button>
        </div>`;
    if (ip) {
      const clean = !ip.is_hosting && !ip.is_proxy;
      html += `
        <div class="ip-grid">
          <div class="meta-item">
            <div class="meta-label">IP-адрес</div>
            <div class="ip-big mono">${esc(ip.ip)}</div>
          </div>
          <div class="meta-item">
            <div class="meta-label">Локация</div>
            <div class="meta-value">${esc(ip.city ? `${ip.country}, ${ip.city}` : ip.country)}</div>
          </div>
          <div class="meta-item" style="flex:1;min-width:140px;">
            <div class="meta-label">Провайдер</div>
            <div class="meta-value">${esc(ip.asn || ip.isp)}</div>
          </div>
          <span class="pill ${clean ? "green" : "orange"}">${clean ? "✓ Чистый ISP" : "⚠ Дата-центр"}</span>
        </div>`;
    } else {
      html += `<div class="hint-muted">Нажми «Проверить IP», чтобы увидеть адрес, который видят зарубежные сайты.</div>`;
    }
    html += `</div>`;

    // Kill Switch Card
    html += `
      <div class="card ${ks ? "blue-highlight" : ""}">
        <div class="card-head">
          <div class="card-title">🔒 Kill Switch (${esc(fwName)})</div>
          <label class="switch">
            <input type="checkbox" id="toggleKs" ${ks ? "checked" : ""} ${busy || !st.is_admin ? "disabled" : ""} />
            <span class="slider"></span>
          </label>
        </div>
        <div class="hint-muted">Блокирует выход в интернет, если VPN выключен или оборвался — реальный IP не утечёт. Чтобы выйти в сеть без VPN, сначала выключи Kill Switch.</div>
      </div>`;

    // Recovery Card
    html += `
      <div class="card">
        <div class="row-between">
          <div>
            <div class="card-title" style="margin-bottom:3px;">🛟 Восстановить сеть</div>
            <div class="hint-muted">Кнопка на случай сбоя: выключает VPN, снимает Kill Switch и сбрасывает кэш DNS.</div>
          </div>
          <button class="btn btn-danger-outline" id="btnEmergency" ${busy || !st.is_admin ? "disabled" : ""}>Сбросить</button>
        </div>
      </div>
    </div>`;

    root.innerHTML = html;

    document.getElementById("btnElevate")?.addEventListener("click", async () => {
      try {
        const res = await api("/api/elevate", "POST");
        showToast(res.message || "Перезапускаем…");
      } catch (e) { showToast(e.message, true); }
    });
    document.getElementById("btnGoServers")?.addEventListener("click", () => switchTab("servers"));
    document.getElementById("btnToggleVpn")?.addEventListener("click", async () => {
      if (!st.vpn_running && !profiles.some((p) => p.enabled)) {
        showToast("Сначала добавь хотя бы один сервер", true);
        switchTab("servers");
        return;
      }
      localBusy = true; render();
      try {
        const res = await api("/api/vpn/toggle", "POST");
        showToast(res.message);
      } catch (e) { showToast(e.message, true); }
      finally { localBusy = false; render(); }
    });
    document.getElementById("outboundSelect")?.addEventListener("change", async (e) => {
      try {
        const res = await api("/api/outbound/select", "POST", { tag: e.target.value });
        showToast(res.message);
        render();
      } catch (err) { showToast(err.message, true); }
    });
    document.getElementById("btnCheckIp")?.addEventListener("click", async () => {
      state.checking_ip = true; render();
      try {
        const res = await api("/api/ip/check", "POST");
        if (res.message) showToast(res.message);
      } catch (e) { showToast(e.message, true); }
      finally { render(); }
    });
    document.getElementById("toggleKs")?.addEventListener("change", async (e) => {
      const enable = e.target.checked;
      localBusy = true; render();
      try {
        const res = await api("/api/killswitch", "POST", { enable });
        showToast(res.message);
      } catch (err) { showToast(err.message, true); }
      finally { localBusy = false; render(); }
    });
    document.getElementById("btnEmergency")?.addEventListener("click", async () => {
      localBusy = true; render();
      try {
        const res = await api("/api/emergency-reset", "POST");
        showToast(res.message);
      } catch (err) { showToast(err.message, true); }
      finally { localBusy = false; render(); }
    });
  }

  // ==================== 2. RULES ====================
  function buildRulesDomainsListsHtml(r) {
    const q = rulesSearch.toLowerCase();
    const cidrs = (r.vpn_ip_cidrs || []).filter((x) => !q || x.toLowerCase().includes(q));
    const suffixes = (r.vpn_domain_suffixes || []).filter((x) => !q || x.toLowerCase().includes(q));
    const exacts = (r.vpn_domains || []).filter((x) => !q || x.toLowerCase().includes(q));
    const keywords = r.vpn_domain_keywords || [];

    let listHtml = "";
    if (cidrs.length) {
      listHtml += `<div class="list-section-title">IP-адреса и подсети через VPN</div><div class="list-box">
        ${cidrs.map((c) => `
          <div class="list-row">
            <span>🌐</span>
            <span class="mono">${esc(c)}</span>
            <span class="tag-sub">${c.endsWith("/32") || c.endsWith("/128") ? "точный IP" : "подсеть"}</span>
            <span style="flex:1"></span>
            <button class="btn-icon danger" data-del-cidr="${esc(c)}" title="Удалить">🗑</button>
          </div>`).join("")}
      </div>`;
    }

    listHtml += `<div class="list-section-title">Сайты через VPN</div><div class="list-box">
      ${suffixes.length ? suffixes.map((d) => `
        <div class="list-row">
          <span>🌍</span>
          <span class="mono">${esc(d)}</span>
          <span class="tag-sub">и поддомены</span>
          <span style="flex:1"></span>
          <button class="btn-icon danger" data-del-suffix="${esc(d)}" title="Удалить">🗑</button>
        </div>`).join("") : `<div class="list-row"><span class="hint-muted">Ничего не найдено</span></div>`}
    </div>`;

    if (exacts.length) {
      listHtml += `<div class="list-section-title">Только точный домен</div><div class="list-box">
        ${exacts.map((d) => `
          <div class="list-row">
            <span>🎯</span>
            <span class="mono">${esc(d)}</span>
            <span style="flex:1"></span>
            <button class="btn-icon danger" data-del-exact="${esc(d)}" title="Удалить">🗑</button>
          </div>`).join("")}
      </div>`;
    }

    listHtml += `
      <div class="list-section-title">По слову в адресе (например, speedtest)</div>
      <div class="row">
        <input type="text" class="input-grow" id="newKeyword" placeholder="Слово в домене…" />
        <button class="btn" id="btnAddKeyword">Добавить</button>
      </div>
      ${keywords.length ? `<div class="list-box">${keywords.map((kw) => `
        <div class="list-row">
          <span>🔎</span>
          <span class="mono">*${esc(kw)}*</span>
          <span style="flex:1"></span>
          <button class="btn-icon danger" data-del-kw="${esc(kw)}" title="Удалить">🗑</button>
        </div>`).join("")}</div>` : ""}`;
    return listHtml;
  }

  function renderRules(root) {
    const r = ensureRulesDraft();
    const busy = localBusy || state.is_busy;

    let bodyHtml = "";
    if (rulesSubTab === "domains") {
      bodyHtml = `
        <div class="row">
          <input type="text" class="input-grow" id="newVpnDomain" placeholder="Домен, ссылка или IP / подсеть (например, example.com или 38.7.145.241)" />
          <button class="btn btn-primary" id="btnAddVpnDomain">Добавить в VPN</button>
        </div>
        <div class="row">
          <input type="text" class="input-grow" id="rulesSearchInput" placeholder="🔍 Поиск по сайтам и IP…" value="${esc(rulesSearch)}" />
          <span class="hint-muted">Сайтов: ${(r.vpn_domain_suffixes || []).length + (r.vpn_domains || []).length} · IP: ${(r.vpn_ip_cidrs || []).length}</span>
        </div>
        <div id="rulesDomainLists">${buildRulesDomainsListsHtml(r)}</div>`;
    } else if (rulesSubTab === "apps") {
      const procs = r.vpn_process_names || [];
      const plat = state.platform || "windows";
      const appHint = plat === "windows"
        ? "Весь трафик этих программ идёт через VPN (указывай имя <code>.exe</code>, например <code>Telegram.exe</code> или <code>Cursor.exe</code>)."
        : plat === "darwin"
        ? "Весь трафик этих программ идёт через VPN (имя процесса, например <code>Telegram</code> или <code>Cursor</code>)."
        : "Весь трафик этих программ идёт через VPN (имя исполняемого файла процесса, например <code>telegram-desktop</code> или <code>firefox</code>).";
      const pickLabel = plat === "windows"
        ? "📁 Выбрать приложение (.exe)…"
        : plat === "darwin"
        ? "📁 Выбрать приложение (.app)…"
        : "📁 Выбрать приложение…";
      const appPlaceholder = plat === "windows"
        ? "Или имя процесса (например, Cursor.exe)"
        : plat === "darwin"
        ? "Или имя процесса (например, Telegram)"
        : "Или имя процесса (например, telegram-desktop)";
      bodyHtml = `
        <div class="hint-muted">${appHint}</div>
        <div class="row">
          <button class="btn btn-primary" id="btnPickExe">${pickLabel}</button>
          <input type="text" class="input-grow" id="newAppName" placeholder="${appPlaceholder}" />
          <button class="btn" id="btnAddApp">Добавить</button>
        </div>
        <div class="list-box">
          ${procs.length ? procs.map((p) => `
            <div class="list-row">
              <span>📦</span>
              <span class="mono" style="flex:1">${esc(p)}</span>
              <button class="btn-icon danger" data-del-app="${esc(p)}" title="Удалить">🗑</button>
            </div>`).join("") : `<div class="list-row"><span class="hint-muted">Список приложений пуст</span></div>`}
        </div>`;
    } else if (rulesSubTab === "direct") {
      const dCidrs = r.direct_ip_cidrs || [];
      const dDoms = r.direct_domain_suffixes || [];
      bodyHtml = `
        <div class="hint-muted">Эти сайты и IP-адреса всегда идут напрямую, даже если попали в готовые списки VPN.</div>
        <div class="row">
          <input type="text" class="input-grow" id="newDirectDomain" placeholder="Домен или IP (например, sberbank.ru или 1.2.3.4)" />
          <button class="btn btn-primary" id="btnAddDirect">Добавить</button>
        </div>`;
      if (!dCidrs.length && !dDoms.length) {
        bodyHtml += `<div class="empty-state"><div class="empty-icon">↪️</div><div class="empty-title">Исключений нет</div><div class="empty-desc">Всё вне VPN-списка уже идёт напрямую. Сюда добавляй только то, что нужно принудительно пустить мимо VPN.</div></div>`;
      } else {
        if (dCidrs.length) {
          bodyHtml += `<div class="list-section-title">IP-адреса и подсети напрямую</div><div class="list-box">
            ${dCidrs.map((c) => `<div class="list-row"><span>🌐</span><span class="mono" style="flex:1">${esc(c)}</span><button class="btn-icon danger" data-del-dcidr="${esc(c)}">🗑</button></div>`).join("")}
          </div>`;
        }
        if (dDoms.length) {
          bodyHtml += `<div class="list-section-title">Сайты напрямую</div><div class="list-box">
            ${dDoms.map((d) => `<div class="list-row"><span>↪️</span><span class="mono" style="flex:1">${esc(d)}</span><button class="btn-icon danger" data-del-ddom="${esc(d)}">🗑</button></div>`).join("")}
          </div>`;
        }
      }
    } else if (rulesSubTab === "rulesets") {
      const enabledSet = new Set(r.enabled_rule_sets || []);
      bodyHtml = `
        <div class="row-between">
          <span class="hint-muted">Готовые наборы доменов и IP для популярных сервисов и заблокированных сайтов.</span>
          <button class="btn btn-sm" id="btnUpdateRuleSets" ${state.updating_rule_sets ? "disabled" : ""}>
            ${state.updating_rule_sets ? '<span class="spinner"></span> Обновляем…' : "⬇ Обновить списки"}
          </button>
        </div>`;
      for (const cat of state.rule_set_categories || []) {
        const items = (state.rule_set_catalog || []).filter((x) => x.category === cat);
        bodyHtml += `<div class="list-section-title">${esc(cat)}</div><div class="list-box">
          ${items.map((item) => `
            <div class="list-row">
              <div class="list-row-main">
                <div style="font-weight:600">${esc(item.title)}</div>
                <div class="tag-sub">${esc(item.description)}</div>
              </div>
              <label class="switch">
                <input type="checkbox" data-toggle-rs="${esc(item.id)}" ${enabledSet.has(item.id) ? "checked" : ""} />
                <span class="slider"></span>
              </label>
            </div>`).join("")}
        </div>`;
      }
    }

    root.innerHTML = `
      <div class="page-full">
        <div class="page-header">
          <h1 class="page-title">Правила и сайты</h1>
          <p class="page-desc">Через VPN идут только сайты, IP-адреса, приложения и списки ниже — остальное работает напрямую. Поддомены и их IP подхватываются автоматически.</p>
          <div class="segmented" id="rulesSeg">
            <button class="seg-btn ${rulesSubTab === "domains" ? "active" : ""}" data-sub="domains">Сайты и IP</button>
            <button class="seg-btn ${rulesSubTab === "apps" ? "active" : ""}" data-sub="apps">Приложения</button>
            <button class="seg-btn ${rulesSubTab === "direct" ? "active" : ""}" data-sub="direct">Исключения</button>
            <button class="seg-btn ${rulesSubTab === "rulesets" ? "active" : ""}" data-sub="rulesets">Готовые списки</button>
          </div>
        </div>
        <div class="list-scroll" id="rulesBody">${bodyHtml}</div>
        <div class="bottom-bar">
          <div>${rulesDirty ? '<span class="dirty-badge">● Есть несохранённые изменения</span>' : '<span class="hint-muted">Изменений нет</span>'}</div>
          <div class="row">
            ${rulesDirty ? '<button class="btn" id="btnCancelRules">Отменить</button>' : ""}
            <button class="btn btn-primary" id="btnSaveRules" ${busy ? "disabled" : ""}>✓ Сохранить и применить</button>
          </div>
        </div>
      </div>`;

    document.getElementById("rulesSeg").addEventListener("click", (e) => {
      const b = e.target.closest(".seg-btn");
      if (!b) return;
      rulesSubTab = b.dataset.sub;
      render();
    });

    const addVpnFn = async () => {
      const inp = document.getElementById("newVpnDomain");
      const raw = inp.value.trim();
      if (!raw) return;
      try {
        const res = await api("/api/rules/normalize", "POST", { input: raw });
        const draft = ensureRulesDraft();
        if (res.kind === "ip") {
          if (!draft.vpn_ip_cidrs.includes(res.value)) {
            draft.vpn_ip_cidrs.unshift(res.value);
            draft.direct_ip_cidrs = draft.direct_ip_cidrs.filter((x) => x !== res.value);
            rulesDirty = true;
            showToast(`Добавлен IP ${res.value}. Нажми «Сохранить и применить».`);
          }
        } else if (res.value) {
          if (!draft.vpn_domain_suffixes.includes(res.value)) {
            draft.vpn_domain_suffixes.unshift(res.value);
            draft.direct_domain_suffixes = draft.direct_domain_suffixes.filter((x) => x !== res.value);
            rulesDirty = true;
          }
        }
        render();
      } catch (err) { showToast(err.message, true); }
    };
    document.getElementById("btnAddVpnDomain")?.addEventListener("click", addVpnFn);
    document.getElementById("newVpnDomain")?.addEventListener("keydown", (e) => { if (e.key === "Enter") addVpnFn(); });

    const bindKeywordInputs = () => {
      const addKwFn = () => {
        const inp = document.getElementById("newKeyword");
        const kw = (inp?.value || "").trim().toLowerCase();
        if (!kw) return;
        const draft = ensureRulesDraft();
        if (!draft.vpn_domain_keywords.includes(kw)) {
          draft.vpn_domain_keywords.push(kw);
          rulesDirty = true;
        }
        render();
      };
      document.getElementById("btnAddKeyword")?.addEventListener("click", addKwFn);
      document.getElementById("newKeyword")?.addEventListener("keydown", (e) => { if (e.key === "Enter") addKwFn(); });
    };

    document.getElementById("rulesSearchInput")?.addEventListener("input", (e) => {
      rulesSearch = e.target.value;
      const box = document.getElementById("rulesDomainLists");
      if (box) {
        box.innerHTML = buildRulesDomainsListsHtml(ensureRulesDraft());
        bindKeywordInputs();
      }
    });

    bindKeywordInputs();

    const addProcess = (raw) => {
      const cleaned = String(raw || "").trim().replace(/^["']+|["']+$/g, "").trim();
      const parts = cleaned.split(/[\\/]/);
      const name = (parts[parts.length - 1] || "").trim();
      if (!name) return;
      const names = ensureRulesDraft().vpn_process_names;
      if (names.some((p) => p.toLowerCase() === name.toLowerCase())) {
        showToast("Приложение уже в списке: " + name);
        return;
      }
      names.unshift(name);
      rulesDirty = true;
      render();
      showToast(`Добавлено: ${name}. Нажми «Сохранить и применить».`);
    };
    const addAppFn = () => addProcess(document.getElementById("newAppName").value);
    document.getElementById("btnAddApp")?.addEventListener("click", addAppFn);
    document.getElementById("newAppName")?.addEventListener("keydown", (e) => { if (e.key === "Enter") addAppFn(); });
    document.getElementById("btnPickExe")?.addEventListener("click", async (e) => {
      const btn = e.currentTarget;
      if (btn.disabled) return;
      btn.disabled = true;
      try {
        const res = await api("/api/rules/pick-exe", "POST");
        addProcess(res.name);
      } catch (err) { showToast(err.message, true); }
      finally { btn.disabled = false; }
    });
    const addDirectFn = async () => {
      const raw = document.getElementById("newDirectDomain").value.trim();
      if (!raw) return;
      try {
        const res = await api("/api/rules/normalize", "POST", { input: raw });
        const draft = ensureRulesDraft();
        if (res.kind === "ip") {
          if (!draft.direct_ip_cidrs.includes(res.value)) { draft.direct_ip_cidrs.unshift(res.value); rulesDirty = true; }
        } else if (res.value) {
          if (!draft.direct_domain_suffixes.includes(res.value)) { draft.direct_domain_suffixes.unshift(res.value); rulesDirty = true; }
        }
        render();
      } catch (err) { showToast(err.message, true); }
    };
    document.getElementById("btnAddDirect")?.addEventListener("click", addDirectFn);
    document.getElementById("newDirectDomain")?.addEventListener("keydown", (e) => { if (e.key === "Enter") addDirectFn(); });

    document.getElementById("btnUpdateRuleSets")?.addEventListener("click", async () => {
      state.updating_rule_sets = true; render();
      try {
        const res = await api("/api/rulesets/update", "POST");
        showToast(res.message);
      } catch (err) { showToast(err.message, true); }
      finally { render(); }
    });

    document.getElementById("rulesBody").addEventListener("click", (e) => {
      const btn = e.target.closest("button");
      if (!btn) return;
      const draft = ensureRulesDraft();
      if (btn.dataset.delCidr) { draft.vpn_ip_cidrs = draft.vpn_ip_cidrs.filter((x) => x !== btn.dataset.delCidr); rulesDirty = true; render(); }
      else if (btn.dataset.delSuffix) { draft.vpn_domain_suffixes = draft.vpn_domain_suffixes.filter((x) => x !== btn.dataset.delSuffix); rulesDirty = true; render(); }
      else if (btn.dataset.delExact) { draft.vpn_domains = draft.vpn_domains.filter((x) => x !== btn.dataset.delExact); rulesDirty = true; render(); }
      else if (btn.dataset.delKw) { draft.vpn_domain_keywords = draft.vpn_domain_keywords.filter((x) => x !== btn.dataset.delKw); rulesDirty = true; render(); }
      else if (btn.dataset.delApp) { draft.vpn_process_names = draft.vpn_process_names.filter((x) => x !== btn.dataset.delApp); rulesDirty = true; render(); }
      else if (btn.dataset.delDcidr) { draft.direct_ip_cidrs = draft.direct_ip_cidrs.filter((x) => x !== btn.dataset.delDcidr); rulesDirty = true; render(); }
      else if (btn.dataset.delDdom) { draft.direct_domain_suffixes = draft.direct_domain_suffixes.filter((x) => x !== btn.dataset.delDdom); rulesDirty = true; render(); }
    });

    document.getElementById("rulesBody").addEventListener("change", (e) => {
      const rsId = e.target.dataset.toggleRs;
      if (!rsId) return;
      const draft = ensureRulesDraft();
      if (e.target.checked) {
        if (!draft.enabled_rule_sets.includes(rsId)) draft.enabled_rule_sets.push(rsId);
      } else {
        draft.enabled_rule_sets = draft.enabled_rule_sets.filter((x) => x !== rsId);
      }
      rulesDirty = true;
      render();
    });

    document.getElementById("btnCancelRules")?.addEventListener("click", () => {
      rulesDraft = structuredClone(state.rules);
      rulesDirty = false;
      render();
    });

    document.getElementById("btnSaveRules")?.addEventListener("click", async () => {
      localBusy = true; render();
      try {
        const res = await api("/api/rules/save", "POST", rulesDraft);
        rulesDirty = false;
        rulesDraft = structuredClone(state.rules);
        showToast(res.message);
      } catch (err) { showToast(err.message, true); }
      finally { localBusy = false; render(); }
    });
  }

  // ==================== 3. CONNECTIONS ====================
  async function refreshConnections() {
    try {
      const data = await api("/api/connections");
      connections = data.connections || [];
      if (state) {
        state.download_total = data.downloadTotal || 0;
        state.upload_total = data.uploadTotal || 0;
      }
      if (activeTab === "connections") render();
    } catch (_) {}
  }

  function buildConnectionsBodyHtml() {
    const q = connSearch.toLowerCase();
    const filtered = connections.filter((c) => {
      const isDirect = (c.chains || []).includes("direct");
      if (connFilter === "direct" && !isDirect) return false;
      if (connFilter === "vpn" && isDirect) return false;
      if (q) {
        const host = c.metadata?.host || c.metadata?.destinationIP || "";
        const hay = `${host} ${processBasename(c.metadata?.processPath)} ${(c.chains || []).join(" ")} ${c.rulePayload || ""}`.toLowerCase();
        if (!hay.includes(q)) return false;
      }
      return true;
    });

    let bodyHtml = "";
    if (!state.status.vpn_running) {
      bodyHtml = `<div class="empty-state"><div class="empty-icon">📡</div><div class="empty-title">VPN выключен</div><div class="empty-desc">Включи VPN, чтобы видеть текущие соединения.</div></div>`;
    } else if (!filtered.length) {
      bodyHtml = `<div class="empty-state"><div class="empty-icon">🔍</div><div class="empty-title">Соединений нет</div><div class="empty-desc">Открой сайт в браузере или измени фильтр.</div></div>`;
    } else {
      const vpnSuf = new Set(state.rules?.vpn_domain_suffixes || []);
      const vpnIps = new Set(state.rules?.vpn_ip_cidrs || []);
      bodyHtml = `<div class="list-box">${filtered.map((c) => {
        const isDirect = (c.chains || []).includes("direct");
        const host = c.metadata?.host || "";
        const dstIp = c.metadata?.destinationIP || "";
        const displayHost = host || dstIp || "—";
        const proc = processBasename(c.metadata?.processPath);
        const ruleStr = c.rule ? ` · ${c.rule}${c.rulePayload ? ": " + c.rulePayload : ""}` : "";

        let target = "";
        let label = "";
        let already = false;
        if (host) {
          const isIp = /^\d{1,3}(\.\d{1,3}){3}$/.test(host) || host.includes(":");
          if (isIp) {
            target = host; label = host;
            already = vpnIps.has(host + "/32") || vpnIps.has(host + "/128");
          } else {
            const sug = suggestedRootDomain(host);
            target = sug; label = sug;
            already = vpnSuf.has(sug);
          }
        } else if (dstIp) {
          target = dstIp; label = dstIp;
          already = vpnIps.has(dstIp + "/32") || vpnIps.has(dstIp + "/128");
        }

        return `
          <div class="list-row">
            <span class="conn-dot ${isDirect ? "direct" : "vpn"}"></span>
            <div class="list-row-main">
              <div class="conn-host mono">${esc(displayHost)}<span class="tag-sub">:${esc(c.metadata?.destinationPort || "")}</span></div>
              <div class="conn-meta">${esc(proc)}${esc(ruleStr)}</div>
            </div>
            <div class="conn-stats">
              <div style="font-size:12px;font-weight:700;color:${isDirect ? "var(--text-secondary)" : "var(--green)"}">${isDirect ? "Напрямую" : "VPN"}</div>
              <div class="tag-sub mono">↓ ${formatBytes(c.download)} ↑ ${formatBytes(c.upload)}</div>
            </div>
            ${isDirect && target ? `<button class="btn btn-sm btn-primary" data-add-vpn="${esc(target)}" ${already || localBusy ? "disabled" : ""}>${already ? "В VPN" : "+ " + esc(label)}</button>` : ""}
          </div>`;
      }).join("")}</div>`;
    }
    return { filteredCount: filtered.length, bodyHtml };
  }

  function renderConnections(root) {
    const { filteredCount, bodyHtml } = buildConnectionsBodyHtml();

    root.innerHTML = `
      <div class="page-full">
        <div class="page-header">
          <h1 class="page-title">Соединения</h1>
          <p class="page-desc">Если сайт или сервер не открывается — выбери «Напрямую», повтори попытку и нажми «+ домен / IP» рядом с нужным адресом.</p>
          <div class="row" style="flex-wrap:wrap;">
            <div class="segmented" id="connSeg">
              <button class="seg-btn ${connFilter === "all" ? "active" : ""}" data-f="all">Все</button>
              <button class="seg-btn ${connFilter === "direct" ? "active" : ""}" data-f="direct">Напрямую</button>
              <button class="seg-btn ${connFilter === "vpn" ? "active" : ""}" data-f="vpn">VPN</button>
            </div>
            <input type="text" class="input-grow" id="connSearchInput" placeholder="🔍 Поиск домена или приложения…" value="${esc(connSearch)}" />
            <button class="btn btn-sm" id="btnConnPause">${connPaused ? "▶ Продолжить" : "⏸ Пауза"}</button>
            <button class="btn btn-sm" id="btnConnRefresh" title="Обновить">↻</button>
          </div>
          <div class="row" style="gap:18px;">
            <span class="hint-muted" id="connActiveCount">Активных: ${filteredCount}</span>
            <span class="hint-muted">Скачано: ${formatBytes(state.download_total)}</span>
            <span class="hint-muted">Отправлено: ${formatBytes(state.upload_total)}</span>
          </div>
        </div>
        <div class="list-scroll" id="connList">${bodyHtml}</div>
      </div>`;

    document.getElementById("connSeg").addEventListener("click", (e) => {
      const b = e.target.closest(".seg-btn");
      if (!b) return;
      connFilter = b.dataset.f;
      render();
    });
    document.getElementById("connSearchInput").addEventListener("input", (e) => {
      connSearch = e.target.value;
      const res = buildConnectionsBodyHtml();
      const listEl = document.getElementById("connList");
      if (listEl) listEl.innerHTML = res.bodyHtml;
      const cntEl = document.getElementById("connActiveCount");
      if (cntEl) cntEl.textContent = `Активных: ${res.filteredCount}`;
    });
    document.getElementById("btnConnPause").addEventListener("click", () => { connPaused = !connPaused; render(); });
    document.getElementById("btnConnRefresh").addEventListener("click", () => refreshConnections());
    document.getElementById("connList").addEventListener("click", async (e) => {
      const btn = e.target.closest("[data-add-vpn]");
      if (!btn) return;
      const targetVal = btn.dataset.addVpn;
      localBusy = true; render();
      try {
        const res = await api("/api/rules/add-target", "POST", { target: targetVal, apply_immediately: true });
        if (!rulesDirty) {
          rulesDraft = structuredClone(state.rules);
        } else if (rulesDraft) {
          // Preserve unsaved edits in Rules draft while merging the newly added target
          const norm = await api("/api/rules/normalize", "POST", { input: targetVal }).catch(() => null);
          if (norm?.kind === "ip" && norm.value && !rulesDraft.vpn_ip_cidrs.includes(norm.value)) {
            rulesDraft.vpn_ip_cidrs.unshift(norm.value);
            rulesDraft.direct_ip_cidrs = rulesDraft.direct_ip_cidrs.filter((x) => x !== norm.value);
          } else if (norm?.value && !rulesDraft.vpn_domain_suffixes.includes(norm.value)) {
            rulesDraft.vpn_domain_suffixes.unshift(norm.value);
            rulesDraft.direct_domain_suffixes = rulesDraft.direct_domain_suffixes.filter((x) => x !== norm.value);
          }
        }
        showToast(res.message);
      } catch (err) { showToast(err.message, true); }
      finally { localBusy = false; render(); }
    });
  }

  // ==================== 4. SERVERS ====================
  function renderServers(root) {
    const pf = state.profiles_file || { default_profile_id: "", profiles: [] };
    const profiles = pf.profiles || [];

    let bodyHtml = "";
    if (!profiles.length) {
      bodyHtml = `<div class="empty-state"><div class="empty-icon">🖥️</div><div class="empty-title">Нет серверов</div><div class="empty-desc">Нажми «Добавить сервер» или «Импорт по ссылке», чтобы добавить первое подключение.</div></div>`;
    } else {
      bodyHtml = `<div class="list-box">${profiles.map((p) => {
        const proto = PROTOCOLS[p.protocol] || PROTOCOLS.hysteria2;
        const isDef = pf.default_profile_id === p.id;
        const isAct = state.status.vpn_running && state.active_outbound_tag === p.id;
        const endpoint = p.server_ports ? `${p.server}:[${p.server_ports}] (${p.hop_interval || "30s"})` : `${p.server}:${p.server_port || 443}`;
        return `
          <div class="list-row" style="padding:12px 14px;">
            <div class="list-row-main">
              <div class="row" style="flex-wrap:wrap;margin-bottom:3px;">
                <strong style="font-size:14px">${esc(p.name)}</strong>
                <span class="pill accent">${esc(proto.badge)}</span>
                ${isDef ? `<span style="font-size:11.5px;font-weight:700;color:var(--orange)">★ Основной</span>` : ""}
                ${isAct ? `<span style="font-size:11.5px;font-weight:700;color:var(--green)">⚡ Активен</span>` : ""}
              </div>
              <div class="tag-sub mono">${esc(endpoint)}${p.sni ? ` · SNI: ${esc(p.sni)}` : ""}</div>
              ${p.notes ? `<div class="tag-sub" style="margin-top:2px">${esc(p.notes)}</div>` : ""}
            </div>
            <label class="switch" title="Включить / выключить">
              <input type="checkbox" data-srv-toggle="${esc(p.id)}" ${p.enabled ? "checked" : ""} />
              <span class="slider"></span>
            </label>
            ${!isDef && p.enabled ? `<button class="btn btn-sm" data-srv-default="${esc(p.id)}">Сделать основным</button>` : ""}
            <button class="btn-icon" data-srv-edit="${esc(p.id)}" title="Изменить">✏️</button>
            <button class="btn-icon danger" data-srv-del="${esc(p.id)}" title="Удалить">🗑</button>
          </div>`;
      }).join("")}</div>`;
    }

    root.innerHTML = `
      <div class="page-full">
        <div class="page-header">
          <h1 class="page-title">Серверы</h1>
          <p class="page-desc">Твои подключения. Можно выбрать основное, добавить новый сервер вручную или вставить готовую ссылку.</p>
          <div class="row-between">
            <div class="row">
              <button class="btn btn-primary" id="btnAddServer">+ Добавить сервер</button>
              <button class="btn" id="btnImportUri">🔗 Импорт по ссылке</button>
            </div>
            <span class="hint-muted">Всего: ${profiles.length}</span>
          </div>
        </div>
        <div class="list-scroll" id="serversBody">${bodyHtml}</div>
      </div>`;

    document.getElementById("btnAddServer").addEventListener("click", () => {
      openServerEditor({
        id: "",
        name: "Новый сервер",
        protocol: "hysteria2",
        enabled: true,
        server: "",
        server_port: 443,
        server_ports: "20000:40000",
        hop_interval: "30s",
        sni: "",
        password: "",
        obfs_password: "",
        uuid: "",
        path: "/",
        up_mbps: 100,
        down_mbps: 100,
        fingerprint: "chrome",
        reality_public_key: "",
        reality_short_id: "",
        notes: "",
      }, true);
    });

    document.getElementById("btnImportUri").addEventListener("click", openUriImportModal);

    document.getElementById("serversBody").addEventListener("change", async (e) => {
      const id = e.target.dataset.srvToggle;
      if (!id) return;
      const next = structuredClone(state.profiles_file);
      const item = next.profiles.find((p) => p.id === id);
      if (item) item.enabled = e.target.checked;
      await saveProfiles(next, false);
    });

    document.getElementById("serversBody").addEventListener("click", async (e) => {
      const defBtn = e.target.closest("[data-srv-default]");
      if (defBtn) {
        const next = structuredClone(state.profiles_file);
        next.default_profile_id = defBtn.dataset.srvDefault;
        await saveProfiles(next, true);
        return;
      }
      const editBtn = e.target.closest("[data-srv-edit]");
      if (editBtn) {
        const found = state.profiles_file.profiles.find((p) => p.id === editBtn.dataset.srvEdit);
        if (found) openServerEditor(structuredClone(found), false);
        return;
      }
      const delBtn = e.target.closest("[data-srv-del]");
      if (delBtn) {
        if (state.profiles_file.profiles.length <= 1) {
          showToast("Нельзя удалить единственный сервер", true);
          return;
        }
        const next = structuredClone(state.profiles_file);
        next.profiles = next.profiles.filter((p) => p.id !== delBtn.dataset.srvDel);
        await saveProfiles(next, true);
      }
    });
  }

  async function saveProfiles(pf, resetCache) {
    localBusy = true; render();
    try {
      const res = await api("/api/profiles/save", "POST", { profiles_file: pf, reset_cache: resetCache });
      showToast(res.message);
    } catch (err) { showToast(err.message, true); }
    finally { localBusy = false; render(); }
  }

  function closeModal() {
    document.getElementById("modalBackdrop").classList.add("hidden");
    document.getElementById("modalCard").innerHTML = "";
  }

  function openUriImportModal() {
    const backdrop = document.getElementById("modalBackdrop");
    const card = document.getElementById("modalCard");
    card.innerHTML = `
      <div class="modal-head">Импорт по ссылке</div>
      <div class="modal-body">
        <div class="hint-muted">Вставь ссылку вида <code>hy2://</code>, <code>vless://</code> или <code>anytls://</code>.</div>
        <textarea id="uriTextarea" class="mono" rows="4" placeholder="hy2://password@example.com:443/?sni=example.com#MyServer"></textarea>
        <div class="error-text hidden" id="uriErr"></div>
      </div>
      <div class="modal-foot">
        <button class="btn" id="uriCancel">Отмена</button>
        <button class="btn btn-primary" id="uriSubmit">Импортировать</button>
      </div>`;
    backdrop.classList.remove("hidden");
    document.getElementById("uriTextarea").focus();
    document.getElementById("uriCancel").addEventListener("click", closeModal);
    document.getElementById("uriSubmit").addEventListener("click", async () => {
      const raw = document.getElementById("uriTextarea").value.trim();
      if (!raw) return;
      try {
        const res = await api("/api/profiles/parse-uri", "POST", { uri: raw });
        closeModal();
        openServerEditor(res.profile, true);
      } catch (err) {
        const el = document.getElementById("uriErr");
        el.textContent = err.message;
        el.classList.remove("hidden");
      }
    });
  }

  function openServerEditor(profile, isNew) {
    const backdrop = document.getElementById("modalBackdrop");
    const card = document.getElementById("modalCard");

    const renderForm = () => {
      const proto = profile.protocol || "hysteria2";
      const pMeta = PROTOCOLS[proto] || PROTOCOLS.hysteria2;
      let extraFields = "";

      const fpBlock = `
        <div class="field">
          <label>Отпечаток браузера</label>
          <select id="fFp">
            ${["chrome", "safari", "firefox", "edge"].map((f) => `<option value="${f}" ${profile.fingerprint === f ? "selected" : ""}>${f[0].toUpperCase() + f.slice(1)}</option>`).join("")}
          </select>
          <div class="field-help">Под какой браузер маскировать TLS.</div>
        </div>`;

      if (proto === "hysteria2") {
        extraFields = `
          <div class="field"><label>Пароль</label><input type="password" id="fPass" value="${esc(profile.password)}" /><div class="field-help">Пароль Hysteria 2.</div></div>
          <div class="field"><label>Salamander (необязательно)</label><input type="password" id="fObfs" value="${esc(profile.obfs_password)}" /><div class="field-help">Пароль обфускации UDP-трафика.</div></div>
          <div class="field-grid">
            <div class="field"><label>Диапазон портов</label><input type="text" id="fPorts" value="${esc(profile.server_ports)}" placeholder="20000:40000" /><div class="field-help">Например, 20000:40000 (или пусто).</div></div>
            <div class="field" style="max-width:130px"><label>Интервал</label><input type="text" id="fHop" value="${esc(profile.hop_interval || "30s")}" /><div class="field-help">Смена порта.</div></div>
          </div>
          <div class="field-grid">
            <div class="field"><label>Отдача (Мбит/с)</label><input type="number" id="fUp" value="${Number(profile.up_mbps || 0)}" /><div class="field-help">Обычно 50–100.</div></div>
            <div class="field"><label>Загрузка (Мбит/с)</label><input type="number" id="fDown" value="${Number(profile.down_mbps || 0)}" /><div class="field-help">Обычно 100.</div></div>
          </div>`;
      } else if (proto === "anytls") {
        extraFields = `
          <div class="field"><label>Пароль</label><input type="password" id="fPass" value="${esc(profile.password)}" /><div class="field-help">Пароль AnyTLS.</div></div>
          ${fpBlock}`;
      } else if (proto === "vless_httpupgrade") {
        extraFields = `
          <div class="field"><label>UUID</label><input type="password" id="fUuid" value="${esc(profile.uuid)}" /><div class="field-help">Идентификатор пользователя VLESS.</div></div>
          <div class="field"><label>Путь (Path)</label><input type="text" id="fPath" value="${esc(profile.path || "/")}" placeholder="/ws" /><div class="field-help">URL-путь на сервере.</div></div>
          ${fpBlock}`;
      } else if (proto === "vless_reality") {
        extraFields = `
          <div class="field"><label>UUID</label><input type="password" id="fUuid" value="${esc(profile.uuid)}" /><div class="field-help">Идентификатор пользователя VLESS.</div></div>
          <div class="field"><label>Public Key (pbk)</label><input type="text" id="fPbk" value="${esc(profile.reality_public_key)}" /><div class="field-help">Публичный ключ REALITY.</div></div>
          <div class="field"><label>Short ID (sid)</label><input type="text" id="fSid" value="${esc(profile.reality_short_id)}" /><div class="field-help">Короткий ID REALITY.</div></div>
          ${fpBlock}`;
      }

      card.innerHTML = `
        <div class="modal-head">${isNew ? "Новый сервер" : "Настройки сервера"}</div>
        <div class="modal-body">
          <div class="field"><label>Название</label><input type="text" id="fName" value="${esc(profile.name)}" placeholder="Например: Литва (Hysteria 2)" /><div class="field-help">Как сервер будет называться в списке.</div></div>
          <div class="field">
            <label>Протокол</label>
            <select id="fProto">
              ${Object.entries(PROTOCOLS).map(([k, v]) => `<option value="${k}" ${proto === k ? "selected" : ""}>${esc(v.name)}</option>`).join("")}
            </select>
            <div class="field-help">${esc(pMeta.desc)}</div>
          </div>
          <div class="field-grid">
            <div class="field"><label>Адрес (IP или домен)</label><input type="text" id="fServer" value="${esc(profile.server)}" placeholder="example.com" /><div class="field-help">Адрес входного сервера.</div></div>
            <div class="field" style="max-width:110px"><label>Порт</label><input type="number" id="fPort" value="${Number(profile.server_port || 443)}" /><div class="field-help">Обычно 443.</div></div>
          </div>
          <div class="field"><label>SNI</label><input type="text" id="fSni" value="${esc(profile.sni)}" placeholder="app.example.uk" /><div class="field-help">Домен для TLS-сертификата или маскировки.</div></div>
          ${extraFields}
          <div class="field"><label>Заметка</label><input type="text" id="fNotes" value="${esc(profile.notes)}" placeholder="Необязательно" /></div>
          <div class="error-text hidden" id="fErr"></div>
        </div>
        <div class="modal-foot">
          <button class="btn" id="fCancel">Отмена</button>
          <button class="btn btn-primary" id="fSave">Сохранить</button>
        </div>`;

      const syncFields = () => {
        profile.name = document.getElementById("fName").value;
        profile.protocol = document.getElementById("fProto").value;
        profile.server = document.getElementById("fServer").value;
        profile.server_port = parseInt(document.getElementById("fPort").value, 10) || 443;
        profile.sni = document.getElementById("fSni").value;
        profile.notes = document.getElementById("fNotes").value;
        if (document.getElementById("fPass")) profile.password = document.getElementById("fPass").value;
        if (document.getElementById("fObfs")) profile.obfs_password = document.getElementById("fObfs").value;
        if (document.getElementById("fPorts")) profile.server_ports = document.getElementById("fPorts").value;
        if (document.getElementById("fHop")) profile.hop_interval = document.getElementById("fHop").value;
        if (document.getElementById("fUp")) profile.up_mbps = parseInt(document.getElementById("fUp").value, 10) || 0;
        if (document.getElementById("fDown")) profile.down_mbps = parseInt(document.getElementById("fDown").value, 10) || 0;
        if (document.getElementById("fUuid")) profile.uuid = document.getElementById("fUuid").value;
        if (document.getElementById("fPath")) profile.path = document.getElementById("fPath").value;
        if (document.getElementById("fPbk")) profile.reality_public_key = document.getElementById("fPbk").value;
        if (document.getElementById("fSid")) profile.reality_short_id = document.getElementById("fSid").value;
        if (document.getElementById("fFp")) profile.fingerprint = document.getElementById("fFp").value;
      };

      document.getElementById("fProto").addEventListener("change", () => {
        syncFields();
        renderForm();
      });
      document.getElementById("fCancel").addEventListener("click", closeModal);
      document.getElementById("fSave").addEventListener("click", async () => {
        syncFields();
        profile.name = profile.name.trim();
        profile.server = profile.server.trim();
        profile.sni = profile.sni.trim();
        profile.server_ports = (profile.server_ports || "").trim().replace(/-/g, ":");
        profile.hop_interval = (profile.hop_interval || "").trim();
        const errEl = document.getElementById("fErr");
        const fail = (msg) => { errEl.textContent = msg; errEl.classList.remove("hidden"); };
        if (!profile.name) return fail("Укажи название.");
        if (!profile.server) return fail("Укажи адрес сервера.");
        if (!Number.isInteger(profile.server_port) || profile.server_port < 1 || profile.server_port > 65535) {
          return fail("Порт должен быть от 1 до 65535.");
        }
        if (!profile.sni) profile.sni = profile.server;
        if (profile.protocol === "hysteria2") {
          if (!(profile.password || "").trim()) return fail("Укажи пароль Hysteria 2.");
          if (profile.server_ports) {
            const m = /^(\d+):(\d+)$/.exec(profile.server_ports);
            const p1 = m ? parseInt(m[1], 10) : 0;
            const p2 = m ? parseInt(m[2], 10) : 0;
            if (!m || p1 < 1 || p2 > 65535 || p1 > p2) {
              return fail("Диапазон портов должен быть вида 20000:40000.");
            }
          }
          if (profile.hop_interval && !/^\d+(ms|s|m|h)$/.test(profile.hop_interval)) {
            return fail("Интервал должен быть вида 30s или 1m.");
          }
          if (profile.up_mbps < 0 || profile.down_mbps < 0) {
            return fail("Скорость не может быть отрицательной.");
          }
        } else if (profile.protocol === "anytls") {
          if (!(profile.password || "").trim()) return fail("Укажи пароль AnyTLS.");
        } else if (profile.protocol === "vless_httpupgrade") {
          if (!(profile.uuid || "").trim()) return fail("Укажи UUID для VLESS.");
        } else if (profile.protocol === "vless_reality") {
          if (!(profile.uuid || "").trim()) return fail("Укажи UUID для VLESS.");
          if (!(profile.reality_public_key || "").trim()) return fail("Укажи Public Key (pbk) для REALITY.");
        }
        const existingIds = new Set((state.profiles_file?.profiles || []).map((p) => p.id));
        if (isNew && (!profile.id || existingIds.has(profile.id))) {
          const slug = profile.name.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "").slice(0, 20) || "server";
          let cand = `${slug}-${Math.floor(100 + Math.random() * 900)}`;
          while (existingIds.has(cand)) cand = `${slug}-${Math.floor(1000 + Math.random() * 9000)}`;
          profile.id = cand;
        }
        const next = structuredClone(state.profiles_file);
        if (isNew) {
          next.profiles.push(profile);
          if (next.profiles.length === 1) next.default_profile_id = profile.id;
        } else {
          const idx = next.profiles.findIndex((p) => p.id === profile.id);
          if (idx >= 0) next.profiles[idx] = profile;
        }
        closeModal();
        await saveProfiles(next, false);
      });
    };

    renderForm();
    backdrop.classList.remove("hidden");
  }

  // ==================== 5. HELP & DIAGNOSTICS ====================
  async function refreshLogs() {
    try {
      const data = await api("/api/diagnostics/logs");
      logsText = data.logs || "";
      if (activeTab === "help") render();
    } catch (_) {}
  }

  function renderHelp(root) {
    const plat = state.platform || "windows";
    const fwName = state.firewall_name || "Firewall";
    const recoveryHint = plat === "windows"
      ? "Нажми «Сбросить» в блоке «Восстановить сеть» на главном экране или в трее. В крайнем случае запусти emergency-reset.bat от имени администратора (лежит рядом с SkrepaTunnel.exe)."
      : plat === "darwin"
      ? "Нажми «Сбросить» в блоке «Восстановить сеть» на главном экране или в меню сверху. В крайнем случае выполни в Терминале: sudo /usr/local/libexec/skrepa-ctl emergency-off"
      : "Нажми «Сбросить» в блоке «Восстановить сеть» на главном экране или в трее. В крайнем случае выполни в терминале: sudo /usr/libexec/skrepatunnel/skrepa-ctl emergency-off";

    const faqs = [
      {
        title: "Как работает разделение трафика?",
        body: "Через VPN идут только сайты, приложения и готовые списки из вкладки «Правила и сайты». Всё остальное (банки, Госуслуги, локальная сеть) идёт напрямую.",
      },
      {
        title: `Как работает Kill Switch (${fwName})?`,
        body: `Через ${fwName} запрещает приложениям выходить в сеть мимо VPN. Пока он включён, реальный IP не утечёт даже при выключении VPN или обрыве связи. Для обычного интернета без VPN выключи Kill Switch.`,
      },
      {
        title: "Сайт не открывается или тормозит?",
        body: "Открой «Соединения» → фильтр «Напрямую» → обнови сайт в браузере → нажми «+ домен» рядом с нужным адресом. Поддомены и их IP подхватятся сами.",
      },
      {
        title: "Пропал интернет — что делать?",
        body: recoveryHint,
      },
    ];

    const upd = state.update_info;
    let updBodyHtml = `<div class="hint-muted">Текущая версия: <strong style="color:var(--text)">v${esc(state.version || "1.0.0")}</strong> (${esc(state.platform_name || plat)}). Обновления проверяются через GitHub Releases с проверкой SHA-256.</div>`;
    if (upd?.has_update) {
      updBodyHtml = `
        <div class="hint-muted" style="margin-bottom:6px">
          Установлена <strong style="color:var(--text)">v${esc(upd.current_version)}</strong> · доступна новая версия <strong style="color:#7dd3fc">v${esc(upd.latest_version)}</strong>
        </div>
        ${upd.release_notes ? `<div class="update-notes">${esc(upd.release_notes)}</div>` : ""}
        <div class="row" style="margin-top:8px;flex-wrap:wrap;">
          ${upd.asset_url ? `<button class="btn btn-primary" id="btnInstallUpdate" ${state.installing_update ? "disabled" : ""}>
            ${state.installing_update ? '<span class="spinner"></span> Скачиваем и проверяем SHA-256…' : `⬇ Скачать и установить v${esc(upd.latest_version)}`}
          </button>` : ""}
          ${upd.release_url ? `<a class="btn" href="${esc(upd.release_url)}" target="_blank" rel="noreferrer">Открыть релиз на GitHub</a>` : ""}
        </div>`;
    } else if (upd?.error) {
      updBodyHtml += `<div class="error-text" style="margin-top:6px">Ошибка проверки: ${esc(upd.error)}</div>`;
    } else if (upd?.latest_version) {
      updBodyHtml += `<div class="hint-green" style="margin-top:6px">✓ Установлена актуальная версия (v${esc(upd.latest_version)})</div>`;
    }

    root.innerHTML = `
      <div class="page-pad">
        <h1 class="page-title">Справка и диагностика</h1>

        <div class="card ${upd?.has_update ? "blue-highlight" : ""}">
          <div class="card-head">
            <div class="card-title">⬆️ Обновления приложения</div>
            <button class="btn btn-sm" id="btnCheckUpdate" ${state.checking_update || state.installing_update ? "disabled" : ""}>
              ${state.checking_update ? '<span class="spinner"></span> Проверяем…' : "↻ Проверить обновления"}
            </button>
          </div>
          ${updBodyHtml}
        </div>

        ${faqs.map((f) => `<div class="card"><div class="card-title" style="margin-bottom:4px">${esc(f.title)}</div><div class="hint-muted">${esc(f.body)}</div></div>`).join("")}

        <div class="card">
          <div class="card-head">
            <div class="card-title">🩺 Проверка серверов</div>
            <button class="btn btn-sm" id="btnRunTest" ${state.running_transport_test ? "disabled" : ""}>
              ${state.running_transport_test ? '<span class="spinner"></span> Проверяем…' : "▶ Запустить проверку"}
            </button>
          </div>
          <div class="hint-muted" style="margin-bottom:8px">Проверяет каждый включённый сервер: внешний IP, доступность сайтов и отклик.</div>
          ${state.transport_test_output ? `<div class="code-box">${esc(state.transport_test_output)}</div>` : ""}
        </div>

        <div class="card">
          <div class="card-head">
            <div class="card-title">📄 Логи</div>
            <div class="row">
              <button class="btn btn-sm" id="btnCopyLogs" ${!logsText ? "disabled" : ""}>Копировать</button>
              <button class="btn btn-sm" id="btnRefreshLogs">↻ Обновить</button>
            </div>
          </div>
          <div class="code-box">${esc(logsText || "Лог пуст.")}</div>
        </div>
      </div>`;

    document.getElementById("btnCheckUpdate")?.addEventListener("click", async () => {
      state.checking_update = true; render();
      try {
        const res = await api("/api/update/check", "POST");
        if (res.message) showToast(res.message);
      } catch (err) { showToast(err.message, true); }
      finally { render(); }
    });

    document.getElementById("btnInstallUpdate")?.addEventListener("click", async () => {
      state.installing_update = true; render();
      try {
        const res = await api("/api/update/install", "POST");
        if (res.message) showToast(res.message);
      } catch (err) { showToast(err.message, true); }
      finally { state.installing_update = false; render(); }
    });

    document.getElementById("btnRunTest").addEventListener("click", async () => {
      state.running_transport_test = true;
      state.transport_test_output = "Проверяем включённые серверы (10–30 секунд)…\n";
      render();
      try {
        await api("/api/diagnostics/test-transports", "POST");
      } catch (err) { showToast(err.message, true); }
      finally { render(); }
    });

    document.getElementById("btnCopyLogs").addEventListener("click", async () => {
      try {
        await navigator.clipboard.writeText(logsText);
        showToast("Логи скопированы");
      } catch (_) { showToast("Не удалось скопировать", true); }
    });

    document.getElementById("btnRefreshLogs").addEventListener("click", refreshLogs);
  }

  // Background polling (non-overlapping setTimeout loop)
  async function poll() {
    try {
      const prevVpn = state?.status?.vpn_running;
      const prevApi = state?.status?.clash_api_up;
      const snap = await api("/api/state");
      const prevKey = state ? JSON.stringify([state.status, state.active_outbound_tag, state.available_outbounds, state.ip_result?.ip, state.is_busy, state.checking_ip, state.update_info?.latest_version, state.update_info?.has_update]) : "";
      applySnapshot(snap);
      const nextKey = JSON.stringify([snap.status, snap.active_outbound_tag, snap.available_outbounds, snap.ip_result?.ip, snap.is_busy, snap.checking_ip, snap.update_info?.latest_version, snap.update_info?.has_update]);
      if (prevKey !== nextKey && document.getElementById("modalBackdrop").classList.contains("hidden")) {
        if (activeTab === "dashboard" || activeTab === "servers" || activeTab === "help") render();
        else if (activeTab === "connections" && (prevVpn !== snap.status.vpn_running || prevApi !== snap.status.clash_api_up)) {
          if (!snap.status.vpn_running) connections = [];
          render();
        }
      }
      if (activeTab === "connections" && !connPaused && snap.status.clash_api_up) {
        await refreshConnections();
      }
    } catch (_) {}
    setTimeout(poll, 2500);
  }

  document.getElementById("modalBackdrop").addEventListener("click", (e) => {
    if (e.target.id === "modalBackdrop") closeModal();
  });

  (async () => {
    try {
      const snap = await api("/api/state");
      applySnapshot(snap);
      render();
    } catch (err) {
      showToast("Ошибка загрузки состояния: " + err.message, true);
    }
    setTimeout(poll, 2500);
  })();
})();
