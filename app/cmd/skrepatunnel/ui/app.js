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
      desc: "Работает через CDN. Запасной канал, если заблокирован IP сервера.",
    },
    vless_reality: {
      name: "VLESS + REALITY (TCP 443)",
      badge: "REALITY",
      desc: "VLESS + REALITY на TCP 443. Требует Public Key и Short ID.",
    },
  };

  // ==================== STRUCTURED INFO POPOVERS ====================
  const INFO_TIPS = {
    mode: {
      title: "Режим работы",
      lead: "Определяет маршрут по умолчанию:",
      items: [
        { label: "Исключения через VPN", text: "весь трафик напрямую, исключения — через VPN" },
        { label: "Исключения без VPN", text: "всё через VPN, исключения — напрямую" },
      ],
      note: "У каждого режима хранится свой отдельный набор исключений.",
    },
    cleanIp: {
      title: "Чистый IP",
      items: [
        { label: "Домашний IP", text: "сайты видят обычный провайдерский адрес, а не дата-центр" },
        { label: "Меньше проверок", text: "реже появляются капчи и ограничения доступа" },
      ],
    },
    killSwitch: {
      title: "Kill Switch",
      items: [
        { label: "Блокировка при обрыве", text: "системный файрвол закрывает выход в сеть, если VPN выключен" },
        { label: "Без утечек", text: "реальный IP-адрес не раскрывается" },
      ],
      note: "Чтобы выйти в интернет без VPN, сначала отключите Kill Switch.",
    },
    forceDirect: {
      title: "Всегда напрямую",
      items: [
        { label: "Высший приоритет", text: "работает поверх всех включённых готовых списков" },
        { label: "Прямой маршрут", text: "указанные сайты и IP всегда идут напрямую" },
      ],
    },
    globalExceptions: {
      title: "Исключения без VPN",
      items: [
        { label: "По умолчанию", text: "весь трафик идёт через VPN" },
        { label: "Исключения", text: "сайты, программы и списки отсюда идут напрямую" },
      ],
    },
    lists: {
      title: "Готовые списки",
      items: [
        { label: "Локальные базы", text: "21 база доменов и IP хранится прямо на устройстве" },
        { label: "Быстрое управление", text: "включаются тумблером и обновляются в 1 клик" },
      ],
    },
    autoconnect: {
      title: "Автоподключение",
      items: [
        { label: "Автостарт туннеля", text: "включает VPN сразу при запуске приложения" },
        { label: "Последний профиль", text: "использует выбранный сервер и режим работы" },
      ],
    },
  };

  // ==================== APP CLIENT STATE ====================
  let state = null;
  let activeTab = "vpn"; // vpn | rules | traffic | more
  let rulesSubTab = "domains"; // domains | apps | lists | direct
  let rulesDraft = null;
  let rulesDirty = false;
  let rulesSearch = "";
  let connFilter = "all"; // all | vpn | direct
  let connSearch = "";
  let connPaused = false;
  let connections = [];
  let logsText = "";

  let onboardingActive = false;
  let onboardingChecked = false;
  let onboardingStep = 1; // 1 = auto-setup, 2 = mode, 3 = first server
  let setupRunning = false;
  let setupDone = false;

  let activeSheet = null; // null | mode | servers | import | editor | update | diag | logs | reset
  let editorProfile = null;
  let editorIsNew = true;
  let openFaq = 0;

  let localBusy = false;
  let localBusyText = "";
  let pingingProxies = false;
  let themePref = localStorage.getItem("skrepa_theme") || "auto"; // auto | dark | light

  let toastTimer = null;
  let activeUndoFn = null;

  // ==================== THEME SYNC ====================
  const mqLight = window.matchMedia("(prefers-color-scheme: light)");
  function applyTheme() {
    const resolved = themePref === "auto" ? (mqLight.matches ? "light" : "dark") : themePref;
    document.documentElement.setAttribute("data-theme", resolved);
  }
  mqLight.addEventListener?.("change", () => {
    if (themePref === "auto") applyTheme();
  });
  applyTheme();

  // ==================== API & HELPERS ====================
  async function api(path, method = "GET", body = null) {
    const opts = { method, headers: { "X-Skrepa-Token": TOKEN } };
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

  function esc(s) {
    return String(s ?? "")
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;");
  }

  function infoIcon(key) {
    return `<button type="button" class="info-btn" data-info="${key}" aria-label="Подробнее">i</button>`;
  }

  function formatBytes(n) {
    n = Number(n || 0);
    const units = ["Б", "КБ", "МБ", "ГБ", "ТБ"];
    let i = 0;
    while (n >= 1024 && i < units.length - 1) { n /= 1024; i++; }
    return (i === 0 ? n.toFixed(0) : n.toFixed(1)) + " " + units[i];
  }

  function formatSpeed(bps) {
    bps = Number(bps || 0);
    if (bps < 1024) return `${bps.toFixed(0)} Б/с`;
    if (bps < 1024 * 1024) return `${(bps / 1024).toFixed(1)} КБ/с`;
    return `${(bps / (1024 * 1024)).toFixed(1)} МБ/с`;
  }

  function formatDuration(startedUnix) {
    if (!startedUnix) return "00:00:00";
    const diff = Math.max(0, Math.floor(Date.now() / 1000) - Number(startedUnix));
    const h = String(Math.floor(diff / 3600)).padStart(2, "0");
    const m = String(Math.floor((diff % 3600) / 60)).padStart(2, "0");
    const s = String(diff % 60).padStart(2, "0");
    return `${h}:${m}:${s}`;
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

  function ensureRulesDraft() {
    if (!rulesDraft) {
      rulesDraft = structuredClone(state?.rules || {});
    }
    rulesDraft.routing_mode = rulesDraft.routing_mode === "global" ? "global" : "selective";
    rulesDraft.vpn_domains ??= [];
    rulesDraft.vpn_domain_suffixes ??= [];
    rulesDraft.vpn_domain_keywords ??= [];
    rulesDraft.vpn_ip_cidrs ??= [];
    rulesDraft.vpn_process_names ??= [];
    rulesDraft.direct_domain_suffixes ??= [];
    rulesDraft.direct_ip_cidrs ??= [];
    rulesDraft.enabled_rule_sets ??= [];
    rulesDraft.global_bypass ??= {};
    rulesDraft.global_bypass.bypass_domains ??= [];
    rulesDraft.global_bypass.bypass_domain_suffixes ??= [];
    rulesDraft.global_bypass.bypass_domain_keywords ??= [];
    rulesDraft.global_bypass.bypass_ip_cidrs ??= [];
    rulesDraft.global_bypass.bypass_process_names ??= [];
    rulesDraft.global_bypass.bypass_rule_sets ??= [];
    return rulesDraft;
  }

  function currentMode() {
    return state?.rules?.routing_mode === "global" ? "global" : "selective";
  }

  function modeMeta(mode) {
    const r = state?.rules || {};
    const gb = r.global_bypass || {};
    if (mode === "global") {
      const domCnt = (gb.bypass_domain_suffixes?.length || 0) + (gb.bypass_domains?.length || 0) + (gb.bypass_ip_cidrs?.length || 0);
      const appCnt = gb.bypass_process_names?.length || 0;
      const listCnt = gb.bypass_rule_sets?.length || 0;
      return {
        id: "global",
        title: "Исключения без VPN",
        shortDesc: "Через VPN · Исключения → Напрямую",
        stats: `${domCnt} сайтов · ${appCnt} прог. · ${listCnt} списков`,
        icon: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="10"/><line x1="2" y1="12" x2="22" y2="12"/><path d="M12 2a15.3 15.3 0 0 1 4 10 15.3 15.3 0 0 1-4 10 15.3 15.3 0 0 1-4-10 15.3 15.3 0 0 1 4-10z"/></svg>`,
      };
    }
    const domCnt = (r.vpn_domain_suffixes?.length || 0) + (r.vpn_domains?.length || 0) + (r.vpn_ip_cidrs?.length || 0);
    const appCnt = r.vpn_process_names?.length || 0;
    const listCnt = r.enabled_rule_sets?.length || 0;
    return {
      id: "selective",
      title: "Исключения через VPN",
      shortDesc: "Напрямую · Исключения → VPN",
      stats: `${domCnt} сайтов · ${appCnt} прог. · ${listCnt} списков`,
      icon: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><polyline points="16 3 21 3 21 8"/><line x1="4" y1="20" x2="21" y2="3"/><polyline points="21 16 21 21 16 21"/><line x1="15" y1="15" x2="21" y2="21"/><line x1="4" y1="4" x2="9" y2="9"/></svg>`,
    };
  }

  function profileDisplayName(tag) {
    if (tag === "proxy-auto") return "Автовыбор (по пингу)";
    const list = state?.profiles_file?.profiles || [];
    const found = list.find((p) => p.id === tag);
    return found ? found.name : (tag || "Сервер не выбран");
  }

  function activeProfileObj() {
    const pf = state?.profiles_file || { default_profile_id: "", profiles: [] };
    const tag = state?.active_outbound_tag || pf.default_profile_id;
    if (tag === "proxy-auto") {
      return { id: "proxy-auto", name: "Автовыбор (по пингу)", badge: "AUTO", endpoint: "Лучший доступный сервер" };
    }
    const found = (pf.profiles || []).find((p) => p.id === tag) || (pf.profiles || []).find((p) => p.enabled);
    if (!found) {
      return { id: "", name: "Добавить сервер", badge: "НЕТ", endpoint: "Нажми, чтобы импортировать ссылку" };
    }
    const proto = PROTOCOLS[found.protocol] || PROTOCOLS.hysteria2;
    const ep = found.server_ports ? `${found.server}:[${found.server_ports}]` : `${found.server}:${found.server_port || 443}`;
    const delay = state?.proxy_delays?.[found.id];
    return {
      id: found.id,
      name: found.name,
      badge: proto.badge,
      endpoint: ep,
      ping: delay > 0 ? `${delay} ms` : null,
    };
  }

  function applySnapshot(snap) {
    state = snap;
    if (snap.platform === "darwin") {
      document.body.classList.add("platform-darwin");
    }
    if (!rulesDirty && snap.rules && (activeTab !== "rules" || !rulesDraft)) {
      rulesDraft = structuredClone(snap.rules);
    }
    if (!onboardingChecked) {
      onboardingChecked = true;
      const hasProfiles = (snap.profiles_file?.profiles || []).length > 0;
      const alreadyReady = snap.status?.is_admin && hasProfiles;
      if (!alreadyReady && !snap.rules?.onboarding_completed) {
        onboardingActive = true;
        onboardingStep = snap.status?.is_admin ? 2 : 1;
        setupDone = !!snap.status?.is_admin;
      }
    }
  }

  // ==================== TOAST (WITH UNDO) ====================
  function showToast(text, tone = "ok", undoFn = null) {
    if (!text) return;
    const el = document.getElementById("toastBanner");
    const dotCol = tone === "err" ? "var(--w-red)" : tone === "warn" ? "var(--w-orange)" : "var(--w-green)";
    activeUndoFn = undoFn;
    el.innerHTML = `
      <span class="toast-dot" style="background:${dotCol}"></span>
      <span class="toast-text">${esc(text)}</span>
      ${undoFn ? `<button class="toast-undo" id="btnToastUndo">Отменить</button>` : ""}`;
    el.classList.add("show");
    if (undoFn) {
      document.getElementById("btnToastUndo")?.addEventListener("click", async () => {
        const fn = activeUndoFn;
        activeUndoFn = null;
        el.classList.remove("show");
        if (fn) await fn();
      });
    }
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => el.classList.remove("show"), undoFn ? 5200 : tone === "err" ? 5500 : 3200);
  }

  // ==================== FLOATING INFO POPOVER ====================
  let pinnedInfoBtn = null;
  function showInfoPopover(btn) {
    const data = INFO_TIPS[btn?.dataset?.info];
    const pop = document.getElementById("infoPopover");
    const win = document.getElementById("appWindow");
    if (!data || !pop || !win) return;

    const itemsHtml = (data.items || []).map((it) => `
      <div class="pop-item">
        <span class="pop-dot"></span>
        <div>
          <strong>${esc(it.label)}</strong>
          <span style="color:var(--w-muted)"> — ${esc(it.text)}</span>
        </div>
      </div>`).join("");

    pop.innerHTML = `
      <div class="pop-title">${esc(data.title)}</div>
      ${data.lead ? `<div class="pop-lead">${esc(data.lead)}</div>` : ""}
      <div class="pop-items">${itemsHtml}</div>
      ${data.note ? `<div class="pop-note">${esc(data.note)}</div>` : ""}`;

    const wRect = win.getBoundingClientRect();
    const bRect = btn.getBoundingClientRect();
    const popW = Math.min(284, wRect.width - 24);
    const leftRaw = bRect.left - wRect.left + bRect.width / 2 - popW / 2;
    const left = Math.max(12, Math.min(wRect.width - popW - 12, leftRaw));

    pop.style.left = `${left}px`;
    pop.style.top = "0px";
    const popH = pop.offsetHeight || 130;
    const topBelow = bRect.bottom - wRect.top + 8;
    const topAbove = bRect.top - wRect.top - popH - 8;
    const top = topBelow + popH + 12 > wRect.height ? Math.max(50, topAbove) : topBelow;

    pop.style.top = `${top}px`;
    pop.classList.add("show");
  }

  function hideInfoPopover() {
    document.getElementById("infoPopover")?.classList.remove("show");
    if (pinnedInfoBtn) {
      pinnedInfoBtn.classList.remove("active");
      pinnedInfoBtn = null;
    }
  }

  const appWindowEl = document.getElementById("appWindow");
  appWindowEl.addEventListener("mouseover", (e) => {
    const btn = e.target.closest(".info-btn");
    if (btn && !pinnedInfoBtn) showInfoPopover(btn);
  });
  appWindowEl.addEventListener("mouseout", (e) => {
    const btn = e.target.closest(".info-btn");
    if (btn && !pinnedInfoBtn) hideInfoPopover();
  });
  appWindowEl.addEventListener("click", (e) => {
    const btn = e.target.closest(".info-btn");
    if (btn) {
      e.stopPropagation();
      if (pinnedInfoBtn === btn) {
        hideInfoPopover();
      } else {
        hideInfoPopover();
        pinnedInfoBtn = btn;
        btn.classList.add("active");
        showInfoPopover(btn);
      }
      return;
    }
    if (pinnedInfoBtn) hideInfoPopover();
  });

  // ==================== SHELL VISUALS ====================
  function updateShellVisuals() {
    if (!state) return;
    const st = state.status;
    const busy = localBusy || state.is_busy;
    const isOn = st.vpn_running;
    const ksLock = !isOn && st.killswitch_enabled;
    const mode = currentMode();
    const meta = modeMeta(mode);

    const aurora = document.getElementById("appAurora");
    const topRight = document.getElementById("topRightWrap");
    const dock = document.getElementById("bottomDock");

    if (onboardingActive) {
      aurora.className = "aurora-bg aurora-onboard";
      dock.classList.add("dock-hidden");
      topRight.innerHTML = `<span class="step-badge">Шаг ${onboardingStep} из 3</span>`;
    } else {
      dock.classList.remove("dock-hidden");
      topRight.innerHTML = `
        <button class="top-mode-pill mode-${mode}" id="btnTopModePill" title="Сменить режим работы">
          <span class="mode-dot"></span>
          <span>${esc(meta.title)}</span>
          <span class="chev">⌄</span>
        </button>`;
      document.getElementById("btnTopModePill")?.addEventListener("click", () => {
        activeSheet = "mode";
        renderSheet();
      });

      aurora.className = "aurora-bg " + (
        busy ? "aurora-connecting" :
        isOn ? (mode === "global" ? "aurora-on-global" : "aurora-on") :
        ksLock ? "aurora-ks" : "aurora-off"
      );
    }

    const idxMap = { vpn: 0, rules: 1, traffic: 2, more: 3 };
    const idx = idxMap[activeTab] ?? 0;
    document.getElementById("dockIndicator").style.transform = `translateX(${idx * 100}%)`;
    document.querySelectorAll(".dock-btn").forEach((b) => {
      b.classList.toggle("active", b.dataset.tab === activeTab);
    });

    const dp = document.getElementById("dirtyPill");
    dp.classList.toggle("show", !onboardingActive && activeTab === "rules" && rulesDirty);
    const applyBtn = document.getElementById("btnApplyRules");
    const discardBtn = document.getElementById("btnDiscardRules");
    if (applyBtn) {
      applyBtn.disabled = busy;
      applyBtn.innerHTML = busy ? '<span class="spinner" style="width:11px;height:11px;"></span> Применяем…' : "Применить";
    }
    if (discardBtn) discardBtn.disabled = busy;

    const updDot = document.getElementById("updateDot");
    updDot.classList.toggle("hidden", !state.update_info?.has_update);
  }

  // ==================== REUSABLE SYMMETRIC MODE CARDS ====================
  function renderModeCardsHtml(attrName) {
    const cur = currentMode();
    const sel = modeMeta("selective");
    const glb = modeMeta("global");

    const flowRow = (label, badgeText, badgeCls) => `
      <div class="flow-row">
        <span class="flow-row-label truncate">${label}</span>
        <span class="badge ${badgeCls}">${badgeText}</span>
      </div>`;

    return `
      <div ${attrName}="selective" class="bubble bubble-clickable ${cur === "selective" ? "bubble-cyan" : ""}" style="padding:13px;">
        <div class="row-between" style="margin-bottom:9px;">
          <div class="row min-w-0">
            <div class="circle-icon cyan" style="width:32px;height:32px;">${sel.icon}</div>
            <div class="min-w-0">
              <div class="truncate" style="font-size:13.5px;font-weight:700;">${sel.title}</div>
              <div class="truncate" style="font-size:11px;color:var(--w-muted);">${sel.stats}</div>
            </div>
          </div>
          <span class="check-badge ${cur === "selective" ? "done" : "pending"}" style="width:20px;height:20px;font-size:11px;${cur === "selective" ? "background:var(--w-cyan);color:#061524;" : ""}">${cur === "selective" ? "✓" : ""}</span>
        </div>
        <div class="stack" style="gap:6px;">
          ${flowRow("Весь трафик", "Напрямую", "muted")}
          ${flowRow("Исключения", "Через VPN", "green")}
        </div>
      </div>

      <div ${attrName}="global" class="bubble bubble-clickable ${cur === "global" ? "bubble-blue" : ""}" style="padding:13px;">
        <div class="row-between" style="margin-bottom:9px;">
          <div class="row min-w-0">
            <div class="circle-icon blue" style="width:32px;height:32px;">${glb.icon}</div>
            <div class="min-w-0">
              <div class="truncate" style="font-size:13.5px;font-weight:700;">${glb.title}</div>
              <div class="truncate" style="font-size:11px;color:var(--w-muted);">${glb.stats}</div>
            </div>
          </div>
          <span class="check-badge ${cur === "global" ? "done" : "pending"}" style="width:20px;height:20px;font-size:11px;${cur === "global" ? "background:var(--w-accent);color:#fff;" : ""}">${cur === "global" ? "✓" : ""}</span>
        </div>
        <div class="stack" style="gap:6px;">
          ${flowRow("Весь трафик", "Через VPN", "green")}
          ${flowRow("Исключения", "Напрямую", "muted")}
        </div>
      </div>`;
  }

  // ==================== ONBOARDING (3-STEP AUTO SETUP) ====================
  function renderOnboarding() {
    const st = state.status;
    const plat = state.platform || "darwin";
    const osName = state.platform_name || "системы";
    const fwName = state.firewall_name || "Firewall";

    const dots = [1, 2, 3].map((n) => `
      <span class="ob-dot" style="width:${onboardingStep === n ? "22px" : "6px"};background:${onboardingStep >= n ? "var(--w-accent)" : "var(--w-border)"};"></span>
    `).join("");

    let body = "";
    if (onboardingStep === 1) {
      const step1Ok = st.singbox_found && (plat !== "windows" || st.wintun_found);
      const step2Ok = st.is_admin || setupDone;
      const step3Ok = step2Ok;

      const badge = (ok, active) => ok
        ? `<span class="check-badge done">✓</span>`
        : active
        ? `<span class="check-badge active"><span class="spinner"></span></span>`
        : `<span class="check-badge pending">•</span>`;

      const adminHint = plat === "windows"
        ? "Windows запросит подтверждение UAC (права администратора)"
        : plat === "darwin"
        ? "macOS запросит пароль администратора один раз"
        : "Linux запросит пароль администратора (Polkit) один раз";

      body = `
        <div class="ob-body">
          <div style="text-align:center;">
            <div class="ob-hero-icon">
              <svg width="42" height="42" viewBox="0 0 64 64" fill="none">
                <path d="M32 10L51 17.5L50.2 35.5C49.4 45.8 41 52 32 55C23 52 14.6 45.8 13.8 35.5L13 17.5L32 10Z" fill="#142947" stroke="#3ddbf2" stroke-width="2.5" stroke-linejoin="round"/>
                <g transform="translate(32,32) rotate(-25)">
                  <path d="M-4 8V-7A4 4 0 0 1 4 -7V7.5A3 3 0 0 1 -2 7.5V-4.5A2 2 0 0 1 2 -4.5V4" stroke="#f0fcff" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/>
                </g>
              </svg>
            </div>
            <h1 class="ob-title">Добро пожаловать</h1>
            <p class="ob-desc">Подготовим ${esc(osName)} за один клик: установим системный помощник, ${esc(fwName)} Kill Switch и проверим встроенные базы правил.</p>
          </div>

          <div class="bubble stack" style="padding:14px;gap:12px;">
            <div class="row">
              ${badge(step1Ok, false)}
              <span style="font-size:12.5px;font-weight:500;">Встроенный sing-box и 21 база списков</span>
            </div>
            <div class="row">
              ${badge(step2Ok, setupRunning)}
              <span style="font-size:12.5px;font-weight:500;">Системный помощник и ${esc(fwName)} Kill Switch</span>
            </div>
            <div class="row">
              ${badge(step3Ok, false)}
              <span style="font-size:12.5px;font-weight:500;">Автоопределение сети (${esc(st.active_interface || osName)})</span>
            </div>
          </div>

          <div class="stack" style="gap:8px;">
            ${step2Ok
              ? `<button class="full-btn green" id="btnObNext1">Готово — выбрать режим →</button>`
              : `<button class="full-btn primary" id="btnStartAutoSetup" ${setupRunning ? "disabled" : ""}>${setupRunning ? '<span class="spinner"></span> Настраиваем систему…' : "⚡ Настроить автоматически"}</button>`
            }
            <div style="text-align:center;font-size:11px;color:var(--w-muted);">${esc(adminHint)}</div>
            ${!step2Ok ? `<button class="meta-reset-btn" id="btnObSkipAll" style="color:var(--w-subtle);margin:0 auto;">Пропустить пока</button>` : ""}
          </div>
        </div>`;
    } else if (onboardingStep === 2) {
      body = `
        <div class="ob-body">
          <div>
            <h1 class="ob-title">Выбери режим работы</h1>
            <p class="ob-desc">У каждого режима свой список исключений. Переключиться можно в любой момент.</p>
          </div>
          <div class="stack" style="gap:10px;">${renderModeCardsHtml("data-ob-mode")}</div>
          <div class="row">
            <button class="full-btn" id="btnObBack2" style="width:auto;padding:11px 20px;">Назад</button>
            <button class="full-btn primary" id="btnObNext2">Продолжить →</button>
          </div>
        </div>`;
    } else {
      const hasSrv = (state.profiles_file?.profiles || []).length > 0;
      body = `
        <div class="ob-body">
          <div>
            <h1 class="ob-title">${hasSrv ? "Серверы готовы" : "Добавь первый сервер"}</h1>
            <p class="ob-desc">${hasSrv
              ? `Найдено серверов: ${state.profiles_file.profiles.length}. Можно добавить ещё по ссылке или сразу открыть VPN.`
              : "Вставь готовую ссылку <span class='mono'>hy2://</span>, <span class='mono'>vless://</span> или <span class='mono'>anytls://</span> — параметры заполнятся автоматически."}</p>
          </div>

          <div class="bubble stack" style="padding:14px;">
            <div class="row-between">
              <span style="font-size:12px;font-weight:600;color:var(--w-muted);">Ссылка подключения</span>
              <button class="chip-btn soft-blue" id="btnObPaste">📋 Вставить</button>
            </div>
            <textarea id="obUriInput" class="bubble-textarea mono" rows="3" placeholder="hy2://password@server:443/?sni=domain#MyServer"></textarea>
            <div class="error-text hidden" id="obUriErr"></div>
          </div>

          <div class="stack" style="gap:8px;">
            <button class="full-btn primary" id="btnObFinish">${hasSrv ? "Открыть SkrepaTunnel" : "Импортировать и открыть"}</button>
            <div class="row-between" style="padding:0 4px;">
              <button class="meta-reset-btn" id="btnObBack3" style="color:var(--w-muted);">← Назад</button>
              <button class="meta-reset-btn" id="btnObSkip" style="color:var(--w-muted);">Добавить позже</button>
            </div>
          </div>
        </div>`;
    }

    return `<div class="ob-wrap"><div class="ob-dots">${dots}</div>${body}</div>`;
  }

  // ==================== 1. MAIN VPN SCREEN (ZERO LAYOUT SHIFT) ====================
  function renderVpnScreen() {
    const st = state.status;
    const busy = localBusy || state.is_busy;
    const isOn = st.vpn_running;
    const ks = st.killswitch_enabled;
    const ksLock = !isOn && !busy && ks;
    const mode = modeMeta(currentMode());
    const srv = activeProfileObj();

    const orbStateCls = busy ? "state-connecting" : isOn ? "state-on" : ksLock ? "state-ks" : "";
    const statusTitle = busy
      ? (localBusyText || state.busy_message || "Выполняем…")
      : isOn
      ? "Защищено"
      : ksLock
      ? "Сеть заблокирована"
      : "Отключено";

    const statusSub = busy
      ? "Применяем конфигурацию…"
      : isOn
      ? `Сессия ${formatDuration(state.vpn_started_at)}`
      : ksLock
      ? "Kill Switch удерживает трафик"
      : !st.is_admin
      ? "Нужна настройка системы"
      : "Нажми на сферу для старта";

    const orbIcon = busy
      ? `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/></svg>`
      : isOn
      ? `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/><path d="m9 12 2 2 4-4"/></svg>`
      : ksLock
      ? `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="11" width="18" height="11" rx="2"/><path d="M7 11V7a5 5 0 0 1 10 0v4"/></svg>`
      : `<svg style="opacity:0.82" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round"><path d="M18.36 6.64a9 9 0 1 1-12.73 0"/><line x1="12" y1="2" x2="12" y2="12"/></svg>`;

    // Fixed-height 28px telemetry slot -> guarantees 0px vertical shift in ALL states!
    let telemetryHtml = "";
    if (busy) {
      telemetryHtml = `<div class="telemetry-pill connecting"><span class="pulse-dot"></span><span>${esc(localBusyText || state.busy_message || "Синхронизация…")}</span></div>`;
    } else if (!st.is_admin) {
      telemetryHtml = `<button class="telemetry-pill alert" id="btnQuickSetup">🔧 Настроить систему →</button>`;
    } else if (!st.singbox_found || (state.platform === "windows" && !st.wintun_found)) {
      telemetryHtml = `<div class="telemetry-pill alert">⚠️ Не найден встроенный sing-box</div>`;
    } else if (isOn) {
      telemetryHtml = `
        <div class="telemetry-pill mono">
          <span class="spd-down" id="spdDown">↓ ${formatSpeed(state.download_bps)}</span>
          <span class="telemetry-sep">|</span>
          <span class="spd-up" id="spdUp">↑ ${formatSpeed(state.upload_bps)}</span>
        </div>`;
    } else if (ksLock) {
      telemetryHtml = `<div class="telemetry-pill ks">🔒 Выход в сеть закрыт · Включи VPN</div>`;
    } else {
      telemetryHtml = `<div class="telemetry-pill">Готов к подключению · Прямой канал</div>`;
    }

    const ip = state.ip_result;
    const ipClean = ip ? (!ip.is_hosting && !ip.is_proxy) : false;
    const ipBadgeText = ip ? (ipClean ? "✓ Чистый IP" : "⚠ Дата-центр") : (isOn ? "Проверить" : "Не проверен");
    const ipBadgeCls = ip ? (ipClean ? "green" : "amber") : "muted";

    return `
      <div class="stack">
        <!-- FIXED-HEIGHT HERO (210px) -->
        <div class="hero-box">
          <div class="orb-wrap">
            <div class="orb-ring-outer ${orbStateCls}"></div>
            ${busy ? `<div class="orb-spinner"></div>` : ""}
            <button class="orb-btn ${orbStateCls}" id="btnOrb" ${busy ? "disabled" : ""} aria-label="${isOn ? "Выключить VPN" : "Включить VPN"}">
              ${orbIcon}
              <span class="orb-caption">${busy ? "Синхр." : isOn ? "Активен" : "Старт"}</span>
            </button>
          </div>
          <div class="hero-status truncate" id="heroStatusTitle">${esc(statusTitle)}</div>
          <div class="hero-sub mono truncate ${ksLock ? "amber" : ""}" id="heroSubLabel">${esc(statusSub)}</div>
          <div class="telemetry-slot" id="telemetrySlot">${telemetryHtml}</div>
        </div>

        <!-- ROUTING MODE BUBBLE (FIXED 58px) -->
        <div class="bubble bubble-clickable main-card-58" id="cardModePicker">
          <div class="row min-w-0">
            <div class="circle-icon ${currentMode() === "selective" ? "cyan" : "blue"}">${mode.icon}</div>
            <div class="min-w-0">
              <div class="card-main-title">
                <span class="truncate">${esc(mode.title)}</span>
                ${infoIcon("mode")}
              </div>
              <div class="card-main-sub truncate">${esc(mode.shortDesc)}</div>
            </div>
          </div>
          <span class="chip-btn">Сменить</span>
        </div>

        <!-- ACTIVE SERVER BUBBLE (FIXED 56px) -->
        <div class="bubble bubble-clickable main-card-56" id="cardServerPicker">
          <div class="row min-w-0">
            <div class="circle-icon blue">
              <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="2" y="2" width="20" height="8" rx="2"/><rect x="2" y="14" width="20" height="8" rx="2"/><line x1="6" y1="6" x2="6.01" y2="6"/><line x1="6" y1="18" x2="6.01" y2="18"/></svg>
            </div>
            <div class="min-w-0">
              <div class="card-main-title">
                <span class="truncate">${esc(srv.name)}</span>
                <span class="badge blue">${esc(srv.badge)}</span>
              </div>
              <div class="card-main-sub truncate">
                ${srv.ping ? `<span style="width:6px;height:6px;border-radius:50%;background:var(--w-green);flex-shrink:0;"></span><span class="mono">${esc(srv.ping)}</span><span>·</span>` : ""}
                <span class="mono truncate">${esc(srv.endpoint)}</span>
              </div>
            </div>
          </div>
          <span style="color:var(--w-muted);font-size:14px;">⌄</span>
        </div>

        <!-- EXTERNAL IP BUBBLE (FIXED 76px) -->
        <div class="bubble main-card-ip">
          <div class="row-between">
            <div class="row" style="gap:6px;">
              <span style="font-size:11.5px;font-weight:600;color:var(--w-muted);">Внешний IP</span>
              ${infoIcon("cleanIp")}
            </div>
            <div class="row" style="gap:6px;">
              <span class="badge ${ipBadgeCls}">${ipBadgeText}</span>
              <button class="icon-circle-btn sm" id="btnCheckIp" ${state.checking_ip ? "disabled" : ""} title="Проверить IP">
                ${state.checking_ip
                  ? `<span class="spinner" style="width:11px;height:11px;"></span>`
                  : `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round"><polyline points="23 4 23 10 17 10"/><path d="M20.49 15a9 9 0 1 1-2.12-9.36L23 10"/></svg>`}
              </button>
            </div>
          </div>
          <button class="ip-value-btn" id="btnCopyIp" title="${ip ? "Скопировать IP" : "Проверить IP"}">
            <div class="ip-big mono truncate">${ip ? esc(ip.ip) : "—"}</div>
            <div class="ip-sub truncate">${ip ? esc((ip.city ? `${ip.country}, ${ip.city}` : ip.country) + (ip.asn || ip.isp ? ` · ${ip.asn || ip.isp}` : "")) : "Нажми ↻, чтобы узнать внешний IP"}</div>
          </button>
        </div>

        <!-- KILL SWITCH BUBBLE (FIXED 56px) -->
        <div class="bubble ${ksLock ? "bubble-amber" : ""} main-card-56">
          <div class="row min-w-0">
            <div class="circle-icon ${ksLock ? "amber" : ks ? "blue" : "muted"}">
              <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="11" width="18" height="11" rx="2"/><path d="M7 11V7a5 5 0 0 1 10 0v4"/></svg>
            </div>
            <div class="min-w-0">
              <div class="card-main-title">
                <span>Kill Switch</span>
                ${infoIcon("killSwitch")}
              </div>
              <div class="card-main-sub truncate ${ksLock ? "amber" : ""}">${ksLock ? "Блокирует сеть без VPN" : `Защита от утечки IP (${esc(state.firewall_name || "Firewall")})`}</div>
            </div>
          </div>
          <button class="mac-switch ${ks ? "on" : ""} ${ksLock ? "amber" : ""}" id="btnToggleKs" ${busy || !st.is_admin ? "disabled" : ""} aria-label="Kill Switch"></button>
        </div>

        <!-- NETWORK META BAR (FIXED 32px) -->
        <div class="meta-footer-bar">
          <span class="truncate">${esc(st.active_interface || state.platform_name || "Сеть")} · DNS <span class="mono">${esc(st.direct_dns || "авто")}</span></span>
          <button class="meta-reset-btn" id="btnQuickReset" ${busy || !st.is_admin ? "disabled" : ""}>Сброс сети</button>
        </div>
      </div>`;
  }

  // ==================== 2. RULES SCREEN ====================
  function buildRulesDomainsHtml(draft) {
    const isSel = draft.routing_mode !== "global";
    const q = rulesSearch.trim().toLowerCase();

    const cidrs = (isSel ? draft.vpn_ip_cidrs : draft.global_bypass.bypass_ip_cidrs).filter((x) => !q || x.toLowerCase().includes(q));
    const suffixes = (isSel ? draft.vpn_domain_suffixes : draft.global_bypass.bypass_domain_suffixes).filter((x) => !q || x.toLowerCase().includes(q));
    const exacts = (isSel ? draft.vpn_domains : draft.global_bypass.bypass_domains).filter((x) => !q || x.toLowerCase().includes(q));
    const keywords = isSel ? draft.vpn_domain_keywords : draft.global_bypass.bypass_domain_keywords;

    const destText = isSel ? "Исключение · через VPN" : "Исключение · напрямую";
    const destStyle = isSel ? "color:var(--w-green);" : "color:var(--w-muted);";

    let html = "";
    if (cidrs.length) {
      html += `<div class="section-label">IP и подсети (${cidrs.length})</div><div class="bubble bubble-list">
        ${cidrs.map((c) => `
          <div class="bubble-row">
            <div class="min-w-0">
              <div class="mono truncate" style="font-size:12.5px;font-weight:600;">${esc(c)}</div>
              <div style="font-size:11px;${destStyle}">${destText}</div>
            </div>
            <button class="icon-circle-btn sm danger" data-del-cidr="${esc(c)}" title="Удалить">✕</button>
          </div>`).join("")}
      </div>`;
    }

    html += `<div class="section-label">Домены и поддомены (${suffixes.length})</div><div class="bubble bubble-list">
      ${suffixes.length ? suffixes.map((d) => `
        <div class="bubble-row">
          <div class="min-w-0">
            <div class="mono truncate" style="font-size:12.5px;font-weight:600;">${esc(d)}</div>
            <div style="font-size:11px;${destStyle}">${destText}</div>
          </div>
          <button class="icon-circle-btn sm danger" data-del-suffix="${esc(d)}" title="Удалить">✕</button>
        </div>`).join("") : `<div class="empty-box">${q ? "Ничего не найдено" : "Список пуст — добавь первый домен или IP выше"}</div>`}
    </div>`;

    if (exacts.length) {
      html += `<div class="section-label">Точный домен (${exacts.length})</div><div class="bubble bubble-list">
        ${exacts.map((d) => `
          <div class="bubble-row">
            <span class="mono truncate min-w-0" style="font-size:12.5px;font-weight:600;">${esc(d)}</span>
            <button class="icon-circle-btn sm danger" data-del-exact="${esc(d)}" title="Удалить">✕</button>
          </div>`).join("")}
      </div>`;
    }

    html += `
      <div class="section-label">По слову в адресе</div>
      <div class="row">
        <input type="text" id="newKeyword" class="bubble-input" placeholder="Слово в домене…" />
        <button class="add-plus-btn" id="btnAddKeyword" title="Добавить слово">+</button>
      </div>
      ${keywords.length ? `<div class="bubble bubble-list">${keywords.map((kw) => `
        <div class="bubble-row">
          <span class="mono truncate min-w-0" style="font-size:12.5px;font-weight:600;">*${esc(kw)}*</span>
          <button class="icon-circle-btn sm danger" data-del-kw="${esc(kw)}" title="Удалить">✕</button>
        </div>`).join("")}</div>` : ""}`;

    return html;
  }

  function renderRulesScreen() {
    const r = ensureRulesDraft();
    const isSel = r.routing_mode !== "global";
    const mode = modeMeta(r.routing_mode);

    const subTabs = isSel
      ? [
          { id: "domains", label: "Сайты" },
          { id: "apps", label: "Программы" },
          { id: "lists", label: "Списки" },
          { id: "direct", label: "Напрямую" },
        ]
      : [
          { id: "domains", label: "Сайты" },
          { id: "apps", label: "Программы" },
          { id: "lists", label: "Списки" },
        ];

    if (!subTabs.some((t) => t.id === rulesSubTab)) rulesSubTab = "domains";
    const subIdx = subTabs.findIndex((t) => t.id === rulesSubTab);

    let bodyHtml = "";
    if (rulesSubTab === "domains") {
      bodyHtml = `
        <div class="row">
          <input type="text" id="inpNewDomain" class="bubble-input" placeholder="Домен, URL или IP (example.com)" />
          <button class="add-plus-btn" id="btnAddDomain" title="Добавить">+</button>
        </div>
        <input type="text" id="rulesSearchInput" class="bubble-input" placeholder="Поиск по сайтам и IP…" value="${esc(rulesSearch)}" />
        <div class="stack" id="rulesDomainLists">${buildRulesDomainsHtml(r)}</div>`;
    } else if (rulesSubTab === "apps") {
      const procs = isSel ? r.vpn_process_names : r.global_bypass.bypass_process_names;
      const plat = state.platform || "darwin";
      const pickLabel = plat === "windows" ? "+ Выбрать программу (.exe)" : plat === "darwin" ? "+ Выбрать программу (.app)" : "+ Выбрать программу";
      const ph = plat === "windows" ? "Или имя процесса (Cursor.exe)" : "Или имя процесса (Telegram)";
      bodyHtml = `
        <button class="full-btn primary rect" id="btnPickExe">${pickLabel}</button>
        <div class="row">
          <input type="text" id="newAppName" class="bubble-input" placeholder="${ph}" />
          <button class="add-plus-btn" id="btnAddApp" title="Добавить">+</button>
        </div>
        <div class="bubble bubble-list">
          ${procs.length ? procs.map((p) => `
            <div class="bubble-row">
              <div class="row min-w-0">
                <span class="circle-icon blue" style="width:28px;height:28px;border-radius:9px;font-size:12px;font-weight:700;">${esc((p[0] || "A").toUpperCase())}</span>
                <div class="min-w-0">
                  <div class="mono truncate" style="font-size:12.5px;font-weight:600;">${esc(p)}</div>
                  <div style="font-size:11px;color:var(--w-muted);">${isSel ? "Исключение · через VPN" : "Исключение · напрямую"}</div>
                </div>
              </div>
              <button class="icon-circle-btn sm danger" data-del-app="${esc(p)}" title="Удалить">✕</button>
            </div>`).join("") : `<div class="empty-box">Программы не добавлены</div>`}
        </div>`;
    } else if (rulesSubTab === "direct" && isSel) {
      const dCidrs = r.direct_ip_cidrs || [];
      const dDoms = r.direct_domain_suffixes || [];
      bodyHtml = `
        <div class="row-between" style="padding:0 2px;">
          <span style="font-size:11.5px;color:var(--w-muted);">Всегда идут напрямую (поверх списков)</span>
          ${infoIcon("forceDirect")}
        </div>
        <div class="row">
          <input type="text" id="inpNewDirect" class="bubble-input" placeholder="Домен или IP (example.com)" />
          <button class="add-plus-btn" id="btnAddDirect" title="Добавить">+</button>
        </div>
        ${(!dCidrs.length && !dDoms.length)
          ? `<div class="bubble"><div class="empty-box">Список пуст — всё вне списков VPN уже идёт напрямую</div></div>`
          : `
            ${dCidrs.length ? `<div class="section-label">IP и подсети напрямую</div><div class="bubble bubble-list">
              ${dCidrs.map((c) => `
                <div class="bubble-row">
                  <span class="mono truncate min-w-0" style="font-size:12.5px;font-weight:600;">${esc(c)}</span>
                  <button class="icon-circle-btn sm danger" data-del-dcidr="${esc(c)}" title="Удалить">✕</button>
                </div>`).join("")}
            </div>` : ""}
            ${dDoms.length ? `<div class="section-label">Сайты напрямую</div><div class="bubble bubble-list">
              ${dDoms.map((d) => `
                <div class="bubble-row">
                  <div class="min-w-0">
                    <div class="mono truncate" style="font-size:12.5px;font-weight:600;">${esc(d)}</div>
                    <div style="font-size:11px;color:var(--w-muted);">Всегда напрямую</div>
                  </div>
                  <button class="icon-circle-btn sm danger" data-del-ddom="${esc(d)}" title="Удалить">✕</button>
                </div>`).join("")}
            </div>` : ""}`}`;
    } else {
      const enabledSet = new Set(isSel ? r.enabled_rule_sets : r.global_bypass.bypass_rule_sets);
      bodyHtml = `
        <div class="row-between" style="padding:0 2px;">
          <div class="row" style="gap:6px;">
            <span style="font-size:11.5px;color:var(--w-muted);">${isSel ? "Готовые списки через VPN" : "Готовые списки напрямую"}</span>
            ${infoIcon("lists")}
          </div>
          <button class="chip-btn" id="btnUpdateRuleSets" ${state.updating_rule_sets ? "disabled" : ""}>
            ${state.updating_rule_sets ? '<span class="spinner" style="width:11px;height:11px;"></span> Обновляем…' : "↻ Обновить"}
          </button>
        </div>`;
      for (const cat of state.rule_set_categories || []) {
        const items = (state.rule_set_catalog || []).filter((x) => x.category === cat);
        if (!items.length) continue;
        bodyHtml += `<div class="section-label">${esc(cat)}</div><div class="bubble bubble-list">
          ${items.map((item) => {
            const on = enabledSet.has(item.id);
            return `
              <div class="bubble-row">
                <div class="min-w-0">
                  <div class="truncate" style="font-size:12.5px;font-weight:700;">${esc(item.title)}</div>
                  <div class="truncate" style="font-size:11px;color:var(--w-muted);">${esc(item.description)}</div>
                </div>
                <button class="mac-switch ${on ? "on" : ""} ${!isSel && on ? "blue" : ""}" data-toggle-rs="${esc(item.id)}" aria-label="${esc(item.title)}"></button>
              </div>`;
          }).join("")}
        </div>`;
      }
    }

    return `
      <div class="stack" style="padding-bottom:${rulesDirty ? "56px" : "0"};">
        <!-- Active Mode Header -->
        <div class="bubble ${isSel ? "bubble-cyan" : "bubble-blue"} row-between" style="padding:10px 14px;">
          <div class="min-w-0">
            <div class="row" style="gap:6px;">
              <span class="truncate" style="font-size:13px;font-weight:700;">${esc(mode.title)}</span>
              ${infoIcon(isSel ? "mode" : "globalExceptions")}
            </div>
            <div class="truncate" style="font-size:11.5px;color:var(--w-muted);">
              ${isSel ? "Исключения этого режима идут через VPN" : "Исключения этого режима идут напрямую"}
            </div>
          </div>
          <button class="chip-btn" id="btnRulesSwitchMode">Сменить</button>
        </div>

        <!-- Single Segmented Control -->
        <div class="seg-track" id="rulesSeg" style="grid-template-columns:repeat(${subTabs.length}, 1fr);">
          <div class="seg-pill-bg" style="width:calc((100% - 6px) / ${subTabs.length});transform:translateX(${subIdx * 100}%);"></div>
          ${subTabs.map((t) => `<button class="seg-item ${rulesSubTab === t.id ? "active" : ""}" data-rsub="${t.id}">${t.label}</button>`).join("")}
        </div>

        ${bodyHtml}
      </div>`;
  }

  // ==================== 3. TRAFFIC SCREEN (DUAL-MODE + UNDO) ====================
  function buildTrafficListHtml() {
    if (!state.status.vpn_running) {
      return `<div class="bubble"><div class="empty-box">Включи VPN, чтобы видеть активные соединения и менять маршруты в 1 клик.</div></div>`;
    }
    const isSel = currentMode() === "selective";
    const q = connSearch.trim().toLowerCase();

    const filtered = connections.filter((c) => {
      const isDirect = (c.chains || []).includes("direct");
      if (connFilter === "direct" && !isDirect) return false;
      if (connFilter === "vpn" && isDirect) return false;
      if (q) {
        const host = c.metadata?.host || c.metadata?.destinationIP || "";
        const hay = `${host} ${processBasename(c.metadata?.processPath)} ${c.rulePayload || ""}`.toLowerCase();
        if (!hay.includes(q)) return false;
      }
      return true;
    });

    if (!filtered.length) {
      return `<div class="bubble"><div class="empty-box">${q ? "По запросу ничего не найдено" : "Активных соединений пока нет — открой любой сайт"}</div></div>`;
    }

    return `<div class="bubble bubble-list">
      ${filtered.map((c) => {
        const isDirect = (c.chains || []).includes("direct");
        const host = c.metadata?.host || "";
        const dstIp = c.metadata?.destinationIP || "";
        const displayHost = host || dstIp || "—";
        const proc = processBasename(c.metadata?.processPath);

        let target = "";
        if (host) {
          const isIp = /^\d{1,3}(\.\d{1,3}){3}$/.test(host) || host.includes(":");
          target = isIp ? host : suggestedRootDomain(host);
        } else if (dstIp) {
          target = dstIp;
        }

        const reason = c.rulePayload ? c.rulePayload : (c.rule === "final" ? "По умолчанию" : (c.rule || "По умолчанию"));
        const busy = localBusy || state.is_busy;

        let actionHtml = "";
        if (target) {
          if (isSel) {
            actionHtml = isDirect
              ? `<button class="chip-btn primary" data-route-target="${esc(target)}" data-route-act="to_vpn" ${busy ? "disabled" : ""}>+ В VPN</button>`
              : `<button class="chip-btn soft-green" data-route-target="${esc(target)}" data-route-act="to_direct" ${busy ? "disabled" : ""} title="Нажми, чтобы направить напрямую">В VPN</button>`;
          } else {
            actionHtml = isDirect
              ? `<button class="chip-btn soft-muted" data-route-target="${esc(target)}" data-route-act="to_vpn" ${busy ? "disabled" : ""} title="Нажми, чтобы вернуть в VPN">Исключение</button>`
              : `<button class="chip-btn" data-route-target="${esc(target)}" data-route-act="to_direct" ${busy ? "disabled" : ""}>В исключения</button>`;
          }
        }

        return `
          <div class="bubble-row">
            <div class="row min-w-0">
              <span class="conn-dot ${isDirect ? "direct" : "vpn"}"></span>
              <div class="min-w-0">
                <div class="mono truncate" style="font-size:12.5px;font-weight:700;">${esc(displayHost)}<span style="font-weight:400;color:var(--w-subtle);">:${esc(c.metadata?.destinationPort || "")}</span></div>
                <div class="truncate" style="font-size:11px;color:var(--w-muted);">${esc(proc)} · ${esc(reason)} · ↓ ${formatBytes(c.download)}</div>
              </div>
            </div>
            ${actionHtml}
          </div>`;
      }).join("")}
    </div>`;
  }

  function renderTrafficScreen() {
    const isSel = currentMode() === "selective";
    const mode = modeMeta(currentMode());
    const vpnCnt = connections.filter((c) => !(c.chains || []).includes("direct")).length;
    const dirCnt = connections.length - vpnCnt;
    const fIdx = { all: 0, vpn: 1, direct: 2 }[connFilter] ?? 0;

    return `
      <div class="stack">
        <div class="bubble ${isSel ? "bubble-cyan" : "bubble-blue"} row-between" style="padding:10px 14px;">
          <div class="min-w-0">
            <div style="font-size:12.5px;font-weight:700;">${esc(mode.title)}</div>
            <div class="truncate" style="font-size:11px;color:var(--w-muted);margin-top:1px;">
              ${isSel ? "Нажми «+ В VPN», чтобы направить сайт через VPN" : "Нажми «В исключения», чтобы направить сайт напрямую"}
            </div>
          </div>
          <div class="row" style="gap:6px;flex-shrink:0;">
            <button class="icon-circle-btn" id="btnConnPause" title="${connPaused ? "Продолжить" : "Пауза"}">${connPaused ? "▶" : "⏸"}</button>
            <button class="icon-circle-btn" id="btnConnRefresh" title="Обновить">↻</button>
          </div>
        </div>

        <div class="seg-track" id="connSeg" style="grid-template-columns:repeat(3, 1fr);">
          <div class="seg-pill-bg" style="width:calc((100% - 6px) / 3);transform:translateX(${fIdx * 100}%);"></div>
          <button class="seg-item ${connFilter === "all" ? "active" : ""}" data-cf="all">
            <span>Все</span><span class="mono" style="opacity:0.7;" id="cntAll">${connections.length}</span>
          </button>
          <button class="seg-item ${connFilter === "vpn" ? "active" : ""}" data-cf="vpn">
            <span style="width:6px;height:6px;border-radius:50%;background:var(--w-green);"></span>
            <span>VPN</span><span class="mono" style="opacity:0.7;" id="cntVpn">${vpnCnt}</span>
          </button>
          <button class="seg-item ${connFilter === "direct" ? "active" : ""}" data-cf="direct">
            <span style="width:6px;height:6px;border-radius:50%;background:var(--w-subtle);"></span>
            <span>Напрямую</span><span class="mono" style="opacity:0.7;" id="cntDir">${dirCnt}</span>
          </button>
        </div>

        <input type="text" id="connSearchInput" class="bubble-input" placeholder="Поиск домена или программы…" value="${esc(connSearch)}" />

        <div class="meta-footer-bar mono">
          <span id="connTotals">↓ ${formatBytes(state.download_total)} · ↑ ${formatBytes(state.upload_total)}</span>
          <span style="font-family:inherit;">${connPaused ? "На паузе" : "В реальном времени"}</span>
        </div>

        <div id="connList">${buildTrafficListHtml()}</div>
      </div>`;
  }

  // ==================== 4. MORE SCREEN (EXPANDED FAQ + CLEAN TOOLS) ====================
  function renderMoreScreen() {
    const plat = state.platform || "darwin";
    const fwName = state.firewall_name || "Firewall";
    const upd = state.update_info;
    const prefs = state.preferences || { auto_connect: false };

    const emergencyCli = plat === "windows"
      ? "В крайнем случае запусти emergency-reset.bat от имени администратора (рядом с SkrepaTunnel.exe)."
      : plat === "darwin"
      ? "В крайнем случае выполни в Терминале:\nsudo /usr/local/libexec/skrepa-ctl emergency-off"
      : "В крайнем случае выполни в терминале:\nsudo /usr/libexec/skrepatunnel/skrepa-ctl emergency-off";

    const faqs = [
      {
        q: "Чем отличаются два режима работы?",
        a: "• Исключения через VPN — весь трафик идёт напрямую, а через VPN идут только добавленные сайты, программы и включённые списки.\n• Исключения без VPN — весь трафик идёт через VPN, а напрямую идут только ваши исключения.\n\nУ каждого режима хранится свой отдельный набор правил.",
      },
      {
        q: "Как быстро добавить сайт в VPN или в исключения?",
        a: "• Открой вкладку «Трафик» при включённом VPN.\n• Найди нужный домен в списке (можно воспользоваться поиском или фильтром).\n• Нажми кнопку справа («+ В VPN» или «В исключения») — правило сразу сохранится и применится автоматически.\n• Если нажал случайно, в уведомлении сверху есть кнопка «Отменить».",
      },
      {
        q: "Что такое готовые списки и нужно ли их обновлять?",
        a: "• В приложение встроена 21 локальная база доменов и IP-подсетей (.srs).\n• Они работают локально без обращений к внешним серверам и мгновенно маршрутизируют популярные сервисы.\n• Нажми «↻ Обновить» во вкладке «Правила → Списки», чтобы скачать свежие версии баз.",
      },
      {
        q: "Как работает Kill Switch?",
        a: `• Kill Switch настраивает системный файрвол (${fwName}) так, чтобы трафик мог выходить только через VPN-туннель.\n• Если VPN выключен или связь оборвалась, доступ в интернет блокируется — ваш реальный IP-адрес не утечёт.\n• Чтобы пользоваться интернетом без VPN, сначала выключите Kill Switch на главном экране.`,
      },
      {
        q: "Зачем добавлять несколько серверов и что такое «Автовыбор»?",
        a: "• Если основной транспорт (например, UDP) временно ограничен провайдером, можно в один клик переключиться на запасной канал (TCP 443 или CDN) прямо в шторке серверов.\n• Режим «Автовыбор (по пингу)» автоматически тестирует включённые серверы и держит активным самый быстрый из них.",
      },
      {
        q: "Чем отличаются протоколы Hysteria 2, AnyTLS, VLESS CDN и REALITY?",
        a: "• Hysteria 2 — быстрый UDP-протокол со сменой портов, лучший выбор по скорости и стабильности.\n• AnyTLS — TCP 443 с маскировкой пакетов; выручает, если провайдер режет UDP.\n• VLESS + HTTPUpgrade (CDN) — трафик идёт через CDN; запасной канал при блокировке прямого IP.\n• VLESS + REALITY — маскировка под обычный HTTPS на TCP 443 с криптографическими ключами.",
      },
      {
        q: "Что означает статус «Чистый IP»?",
        a: "• Приложение проверяет ваш внешний IP после подключения.\n• «Чистый IP» означает, что сайты видят его как обычный домашний/провайдерский адрес, а не хостинг или дата-центр — это заметно снижает количество капч и проверок.",
      },
      {
        q: "Как направить через VPN целую программу?",
        a: "• Открой «Правила → Программы» и нажми «+ Выбрать программу» (или введи имя процесса вручную).\n• Нажми «Применить» в появившейся снизу капсуле — приложение перезапустит маршрутизацию, и весь трафик выбранной программы пойдёт по правилу активного режима.",
      },
      {
        q: "Пропал интернет или произошёл сбой — как восстановить сеть?",
        a: `• Нажми красную кнопку «Восстановить сеть» ниже (или «Сброс сети» на главном экране / в меню трея).\n• Это выключит VPN, полностью снимет правила Kill Switch и очистит кэш DNS.\n\n${emergencyCli}`,
      },
    ];

    const themeIdx = { auto: 0, dark: 1, light: 2 }[themePref] ?? 0;

    return `
      <div class="stack">
        <div class="row-between" style="padding:2px 2px 0 2px;">
          <h2 style="margin:0;font-size:18px;font-weight:700;letter-spacing:-0.02em;">Настройки и помощь</h2>
          <span class="badge muted mono">v${esc(state.version || "1.0.0")}</span>
        </div>

        <!-- Behavior & Theme -->
        <div class="bubble bubble-list">
          <div class="bubble-row">
            <div class="row" style="gap:6px;">
              <span style="font-size:12.5px;font-weight:600;">Автоподключение при запуске</span>
              ${infoIcon("autoconnect")}
            </div>
            <button class="mac-switch ${prefs.auto_connect ? "on" : ""}" id="toggleAutoConnect" aria-label="Автоподключение"></button>
          </div>
          <div class="bubble-row" style="flex-direction:column;align-items:stretch;gap:8px;">
            <span style="font-size:12px;font-weight:600;color:var(--w-muted);">Тема оформления</span>
            <div class="seg-track" id="themeSeg" style="grid-template-columns:repeat(3, 1fr);">
              <div class="seg-pill-bg" style="width:calc((100% - 6px) / 3);transform:translateX(${themeIdx * 100}%);"></div>
              <button class="seg-item ${themePref === "auto" ? "active" : ""}" data-theme-pref="auto">Авто</button>
              <button class="seg-item ${themePref === "dark" ? "active" : ""}" data-theme-pref="dark">Тёмная</button>
              <button class="seg-item ${themePref === "light" ? "active" : ""}" data-theme-pref="light">Светлая</button>
            </div>
          </div>
        </div>

        <!-- Tools Disclosure List -->
        <div class="bubble bubble-list">
          <button class="disclosure-row" id="rowUpdate">
            <div class="min-w-0">
              <div class="disclosure-title">
                <span>Обновление приложения</span>
                ${upd?.has_update ? `<span class="badge solid-blue">v${esc(upd.latest_version)}</span>` : ""}
              </div>
              <div class="disclosure-sub truncate">${upd?.has_update ? "Доступна новая версия · проверка SHA-256" : `Текущая версия v${esc(state.version || "1.0.0")} (${esc(state.platform_name || plat)})`}</div>
            </div>
            <span class="disclosure-chev">›</span>
          </button>

          <button class="disclosure-row" id="rowDiag">
            <div class="min-w-0">
              <div class="disclosure-title">Проверка серверов</div>
              <div class="disclosure-sub">Внешний IP, доступность сайтов и отклик каналов</div>
            </div>
            <span class="disclosure-chev">›</span>
          </button>

          <button class="disclosure-row" id="rowLogs">
            <div class="min-w-0">
              <div class="disclosure-title">Журнал событий (логи)</div>
              <div class="disclosure-sub">Просмотр и копирование логов sing-box</div>
            </div>
            <span class="disclosure-chev">›</span>
          </button>

          <button class="disclosure-row" id="rowOnboarding">
            <div class="min-w-0">
              <div class="disclosure-title">Повторить автонастройку</div>
              <div class="disclosure-sub">Мастер системного помощника, режима и сервера</div>
            </div>
            <span class="disclosure-chev">›</span>
          </button>
        </div>

        <!-- Expanded FAQ -->
        <div class="section-label">Частые вопросы (FAQ)</div>
        <div class="bubble bubble-list">
          ${faqs.map((f, idx) => `
            <div style="${idx < faqs.length - 1 ? "border-bottom:1px solid var(--w-border);" : ""}">
              <button class="faq-btn" data-faq="${idx}">
                <span>${esc(f.q)}</span>
                <span style="color:var(--w-muted);font-size:14px;flex-shrink:0;">${openFaq === idx ? "−" : "+"}</span>
              </button>
              ${openFaq === idx ? `<div class="faq-body">${esc(f.a)}</div>` : ""}
            </div>`).join("")}
        </div>

        <!-- Emergency Network Reset -->
        <button class="full-btn danger-soft" id="btnMoreReset" ${localBusy || state.is_busy || !state.status.is_admin ? "disabled" : ""}>
          Восстановить сеть (аварийный сброс)
        </button>
      </div>`;
  }

  // ==================== BOTTOM SHEETS ====================
  function closeSheet() {
    activeSheet = null;
    document.getElementById("sheetBackdrop").classList.remove("open");
  }

  function renderSheet() {
    const bd = document.getElementById("sheetBackdrop");
    const panel = document.getElementById("sheetPanel");
    if (!activeSheet || onboardingActive || !state) {
      bd.classList.remove("open");
      return;
    }

    let html = `<div class="sheet-handle"></div>`;

    if (activeSheet === "mode") {
      html += `
        <div class="row-between" style="margin-bottom:12px;">
          <div>
            <div class="sheet-title">Режим работы</div>
            <div class="sheet-sub">У каждого режима свой список исключений</div>
          </div>
          <button class="icon-circle-btn ghost" id="btnCloseSheet">✕</button>
        </div>
        <div class="stack">${renderModeCardsHtml("data-sheet-mode")}</div>
        ${state.status.vpn_running ? `<div style="text-align:center;font-size:11px;color:var(--w-muted);margin-top:10px;">При смене режима туннель сразу применит новые правила</div>` : ""}`;
    } else if (activeSheet === "servers") {
      const pf = state.profiles_file || { default_profile_id: "", profiles: [] };
      const profiles = pf.profiles || [];
      const vpnOn = state.status.vpn_running;
      const activeTag = vpnOn ? (state.active_outbound_tag || pf.default_profile_id) : pf.default_profile_id;

      html += `
        <div class="row-between" style="margin-bottom:10px;flex-shrink:0;">
          <div class="sheet-title">Серверы</div>
          <div class="row" style="gap:5px;">
            <button class="chip-btn soft-blue" id="btnPingAll" ${pingingProxies ? "disabled" : ""}>${pingingProxies ? '<span class="spinner" style="width:10px;height:10px;"></span>' : "⚡ Пинг"}</button>
            <button class="chip-btn" id="btnOpenImport">🔗 Ссылка</button>
            <button class="chip-btn" id="btnOpenNewSrv">+ Новый</button>
            <button class="icon-circle-btn ghost" id="btnCloseSheet">✕</button>
          </div>
        </div>
        <div class="sheet-scroll stack" style="gap:8px;padding-bottom:2px;">
          ${state.status.clash_api_up && profiles.filter((p) => p.enabled).length > 1 ? `
            <div data-pick-srv="proxy-auto" class="bubble bubble-clickable ${activeTag === "proxy-auto" ? "bubble-blue" : ""}" style="padding:10px 12px;">
              <div class="row-between">
                <div class="min-w-0">
                  <div class="row" style="gap:6px;">
                    <span class="truncate" style="font-size:13px;font-weight:700;">Автовыбор (по пингу)</span>
                    <span class="badge cyan">AUTO</span>
                  </div>
                  <div style="font-size:11px;color:var(--w-muted);margin-top:2px;">Автоматически выбирает быстрый сервер</div>
                </div>
                <span class="check-badge ${activeTag === "proxy-auto" ? "done" : "pending"}" style="width:20px;height:20px;${activeTag === "proxy-auto" ? "background:var(--w-accent);color:#fff;" : ""}">${activeTag === "proxy-auto" ? "✓" : ""}</span>
              </div>
            </div>` : ""}
          ${profiles.length ? profiles.map((p) => {
            const proto = PROTOCOLS[p.protocol] || PROTOCOLS.hysteria2;
            const isSel = activeTag === p.id;
            const isDef = pf.default_profile_id === p.id;
            const ep = p.server_ports ? `${p.server}:[${p.server_ports}]` : `${p.server}:${p.server_port || 443}`;
            const delay = state.proxy_delays?.[p.id];
            return `
              <div class="bubble ${isSel ? "bubble-blue" : ""}" style="padding:10px 12px;${!p.enabled ? "opacity:0.55;" : ""}">
                <div class="row-between" style="gap:8px;">
                  <div class="min-w-0 ${p.enabled ? "bubble-clickable" : ""}" style="background:transparent;border:none;box-shadow:none;" ${p.enabled ? `data-pick-srv="${esc(p.id)}"` : ""}>
                    <div class="row" style="gap:5px;">
                      <span class="truncate" style="font-size:13px;font-weight:700;">${esc(p.name)}</span>
                      <span class="badge muted">${esc(proto.badge)}</span>
                      ${isDef ? `<span style="font-size:10.5px;color:var(--w-orange);font-weight:700;">★</span>` : ""}
                    </div>
                    <div class="mono truncate" style="font-size:11px;color:var(--w-muted);margin-top:2px;">${esc(ep)}${delay > 0 ? ` · ${delay} ms` : ""}</div>
                  </div>
                  <div class="row" style="gap:5px;flex-shrink:0;">
                    <button class="icon-circle-btn sm ghost" data-srv-edit="${esc(p.id)}" title="Изменить">✎</button>
                    <button class="icon-circle-btn sm danger" data-srv-del="${esc(p.id)}" title="Удалить">✕</button>
                    <button class="mac-switch ${p.enabled ? "on" : ""}" style="transform:scale(0.84);" data-srv-toggle="${esc(p.id)}" title="Включить / выключить"></button>
                  </div>
                </div>
              </div>`;
          }).join("") : `<div class="empty-box">Серверов пока нет. Нажми «🔗 Ссылка» или «+ Новый».</div>`}
        </div>`;
    } else if (activeSheet === "import") {
      html += `
        <div class="row-between" style="margin-bottom:8px;">
          <div class="sheet-title">Импорт по ссылке</div>
          <button class="icon-circle-btn ghost" id="btnCloseSheet">✕</button>
        </div>
        <div class="sheet-sub" style="margin-bottom:10px;">Поддерживаются <span class="mono">hy2://</span>, <span class="mono">vless://</span> и <span class="mono">anytls://</span>.</div>
        <textarea id="uriTextarea" class="bubble-textarea mono" rows="4" placeholder="hy2://password@example.com:443/?sni=example.com#MyServer"></textarea>
        <div class="error-text hidden" id="uriErr" style="margin-top:6px;"></div>
        <div class="row" style="margin-top:12px;">
          <button class="full-btn" id="btnBackServers">Назад</button>
          <button class="full-btn primary" id="btnUriSubmit">Импортировать</button>
        </div>`;
    } else if (activeSheet === "editor" && editorProfile) {
      const p = editorProfile;
      const proto = p.protocol || "hysteria2";
      const pMeta = PROTOCOLS[proto] || PROTOCOLS.hysteria2;
      const fpBlock = `
        <div class="field">
          <label>Отпечаток TLS</label>
          <select id="fFp" class="bubble-select">
            ${["chrome", "safari", "firefox", "edge"].map((f) => `<option value="${f}" ${p.fingerprint === f ? "selected" : ""}>${f[0].toUpperCase() + f.slice(1)}</option>`).join("")}
          </select>
        </div>`;

      let extra = "";
      if (proto === "hysteria2") {
        extra = `
          <div class="field"><label>Пароль Hysteria 2</label><input type="password" id="fPass" class="bubble-input" value="${esc(p.password)}" /></div>
          <div class="field"><label>Salamander (необязательно)</label><input type="password" id="fObfs" class="bubble-input" value="${esc(p.obfs_password)}" /></div>
          <div class="field-grid">
            <div class="field"><label>Порты (Hop)</label><input type="text" id="fPorts" class="bubble-input mono" value="${esc(p.server_ports)}" placeholder="20000:40000" /></div>
            <div class="field" style="max-width:110px;"><label>Интервал</label><input type="text" id="fHop" class="bubble-input mono" value="${esc(p.hop_interval || "30s")}" /></div>
          </div>
          <div class="field-grid">
            <div class="field"><label>Отдача (Мбит/с)</label><input type="number" id="fUp" class="bubble-input mono" value="${Number(p.up_mbps || 0)}" /></div>
            <div class="field"><label>Загрузка (Мбит/с)</label><input type="number" id="fDown" class="bubble-input mono" value="${Number(p.down_mbps || 0)}" /></div>
          </div>`;
      } else if (proto === "anytls") {
        extra = `<div class="field"><label>Пароль AnyTLS</label><input type="password" id="fPass" class="bubble-input" value="${esc(p.password)}" /></div>${fpBlock}`;
      } else if (proto === "vless_httpupgrade") {
        extra = `
          <div class="field"><label>UUID</label><input type="password" id="fUuid" class="bubble-input mono" value="${esc(p.uuid)}" /></div>
          <div class="field"><label>Путь (Path)</label><input type="text" id="fPath" class="bubble-input mono" value="${esc(p.path || "/")}" placeholder="/ws" /></div>
          ${fpBlock}`;
      } else if (proto === "vless_reality") {
        extra = `
          <div class="field"><label>UUID</label><input type="password" id="fUuid" class="bubble-input mono" value="${esc(p.uuid)}" /></div>
          <div class="field"><label>Public Key (pbk)</label><input type="text" id="fPbk" class="bubble-input mono" value="${esc(p.reality_public_key)}" /></div>
          <div class="field"><label>Short ID (sid)</label><input type="text" id="fSid" class="bubble-input mono" value="${esc(p.reality_short_id)}" /></div>
          ${fpBlock}`;
      }

      html += `
        <div class="row-between" style="margin-bottom:10px;flex-shrink:0;">
          <div class="sheet-title">${editorIsNew ? "Новый сервер" : "Настройки сервера"}</div>
          <button class="icon-circle-btn ghost" id="btnCloseSheet">✕</button>
        </div>
        <div class="sheet-scroll stack" style="gap:9px;padding-bottom:4px;">
          <div class="field"><label>Название</label><input type="text" id="fName" class="bubble-input" value="${esc(p.name)}" placeholder="Название сервера" /></div>
          <div class="field">
            <label>Протокол</label>
            <select id="fProto" class="bubble-select">
              ${Object.entries(PROTOCOLS).map(([k, v]) => `<option value="${k}" ${proto === k ? "selected" : ""}>${esc(v.name)}</option>`).join("")}
            </select>
            <div class="field-help">${esc(pMeta.desc)}</div>
          </div>
          <div class="field-grid">
            <div class="field"><label>Адрес (IP или домен)</label><input type="text" id="fServer" class="bubble-input mono" value="${esc(p.server)}" placeholder="example.com" /></div>
            <div class="field" style="max-width:96px;"><label>Порт</label><input type="number" id="fPort" class="bubble-input mono" value="${Number(p.server_port || 443)}" /></div>
          </div>
          <div class="field"><label>SNI</label><input type="text" id="fSni" class="bubble-input mono" value="${esc(p.sni)}" placeholder="example.com" /></div>
          ${extra}
          <div class="field"><label>Заметка</label><input type="text" id="fNotes" class="bubble-input" value="${esc(p.notes)}" placeholder="Необязательно" /></div>
          <div class="error-text hidden" id="fErr"></div>
          <div class="row" style="margin-top:4px;">
            <button class="full-btn" id="btnBackServers">Назад</button>
            <button class="full-btn primary" id="btnSaveServer">Сохранить</button>
          </div>
        </div>`;
    } else if (activeSheet === "update") {
      const upd = state.update_info;
      html += `
        <div class="row-between" style="margin-bottom:10px;">
          <div>
            <div class="sheet-title">Обновление приложения</div>
            <div class="sheet-sub">Текущая версия v${esc(state.version || "1.0.0")} · GitHub Releases (SHA-256)</div>
          </div>
          <button class="icon-circle-btn ghost" id="btnCloseSheet">✕</button>
        </div>
        ${upd?.has_update ? `
          <div class="bubble bubble-blue" style="padding:12px;margin-bottom:10px;">
            <div style="font-weight:700;font-size:13.5px;">Доступна версия v${esc(upd.latest_version)}</div>
            ${upd.release_notes ? `<div class="code-box" style="margin-top:8px;max-height:140px;min-height:48px;">${esc(upd.release_notes)}</div>` : ""}
          </div>
          <div class="stack" style="gap:8px;">
            ${upd.asset_url ? `<button class="full-btn primary" id="btnInstallUpdate" ${state.installing_update ? "disabled" : ""}>${state.installing_update ? '<span class="spinner"></span> Скачиваем и проверяем SHA-256…' : `⬇ Скачать и установить v${esc(upd.latest_version)}`}</button>` : ""}
            ${upd.release_url ? `<a class="full-btn" href="${esc(upd.release_url)}" target="_blank" rel="noreferrer" style="text-decoration:none;">Открыть релиз на GitHub</a>` : ""}
          </div>
        ` : `
          <div class="bubble" style="padding:12px;margin-bottom:12px;font-size:12.5px;color:var(--w-muted);">
            ${upd?.error ? `<span class="error-text">Ошибка проверки: ${esc(upd.error)}</span>` : upd?.latest_version ? `<span style="color:var(--w-green);font-weight:600;">✓ Установлена актуальная версия (v${esc(upd.latest_version)})</span>` : "Нажми «Проверить обновления», чтобы сверить последний релиз."}
          </div>
          <button class="full-btn primary" id="btnCheckUpdate" ${state.checking_update ? "disabled" : ""}>${state.checking_update ? '<span class="spinner"></span> Проверяем…' : "↻ Проверить обновления"}</button>
        `}`;
    } else if (activeSheet === "diag") {
      html += `
        <div class="row-between" style="margin-bottom:8px;">
          <div class="sheet-title">Проверка серверов</div>
          <button class="icon-circle-btn ghost" id="btnCloseSheet">✕</button>
        </div>
        <div class="sheet-sub" style="margin-bottom:10px;">Проверяет каждый включённый сервер: внешний IP, доступность и отклик.</div>
        <div class="code-box" id="diagOutputBox">${esc(state.transport_test_output || "Нажми «Запустить проверку», чтобы протестировать включённые серверы.")}</div>
        <button class="full-btn primary" id="btnRunDiag" style="margin-top:12px;" ${state.running_transport_test ? "disabled" : ""}>
          ${state.running_transport_test ? '<span class="spinner"></span> Проверяем (10–30 сек)…' : "▶ Запустить проверку"}
        </button>`;
    } else if (activeSheet === "logs") {
      html += `
        <div class="row-between" style="margin-bottom:10px;">
          <div class="sheet-title">Журнал событий (логи)</div>
          <div class="row" style="gap:6px;">
            <button class="icon-circle-btn sm" id="btnRefreshLogs" title="Обновить">↻</button>
            <button class="icon-circle-btn ghost" id="btnCloseSheet">✕</button>
          </div>
        </div>
        <div class="code-box" id="logsCodeBox">${esc(logsText || "Загружаем логи…")}</div>
        <div class="row" style="margin-top:12px;">
          <button class="full-btn primary" id="btnCopyLogs" ${!logsText ? "disabled" : ""}>Копировать логи</button>
          <button class="full-btn" id="btnCloseSheet2" style="width:auto;padding:11px 18px;">Закрыть</button>
        </div>`;
    } else if (activeSheet === "reset") {
      html += `
        <div style="text-align:center;padding:4px 0;">
          <div class="circle-icon" style="width:48px;height:48px;margin:0 auto 10px auto;background:var(--w-red-soft);color:var(--w-red);font-size:22px;">🛟</div>
          <div class="sheet-title">Восстановить сеть?</div>
          <p style="font-size:12.5px;color:var(--w-muted);margin:8px 0 16px 0;line-height:1.45;">
            Выключит VPN, снимет правила Kill Switch (${esc(state.firewall_name || "Firewall")}) и очистит кэш DNS.
          </p>
          <div class="row">
            <button class="full-btn" id="btnCloseSheet">Отмена</button>
            <button class="full-btn danger" id="btnConfirmReset">Сбросить сеть</button>
          </div>
        </div>`;
    }

    panel.innerHTML = html;
    bd.classList.add("open");
    bindSheetEvents();
  }

  function bindSheetEvents() {
    const panel = document.getElementById("sheetPanel");
    document.getElementById("btnCloseSheet")?.addEventListener("click", closeSheet);
    document.getElementById("btnCloseSheet2")?.addEventListener("click", closeSheet);
    document.getElementById("btnBackServers")?.addEventListener("click", () => { activeSheet = "servers"; renderSheet(); });

    // Mode sheet
    panel.querySelectorAll("[data-sheet-mode]").forEach((el) => {
      el.addEventListener("click", async () => {
        const nextMode = el.dataset.sheetMode;
        closeSheet();
        if (nextMode === currentMode()) return;
        await selectRoutingMode(nextMode);
      });
    });

    // Servers sheet
    document.getElementById("btnOpenImport")?.addEventListener("click", () => { activeSheet = "import"; renderSheet(); });
    document.getElementById("btnOpenNewSrv")?.addEventListener("click", () => {
      editorIsNew = true;
      editorProfile = {
        id: "", name: "Новый сервер", protocol: "hysteria2", enabled: true,
        server: "", server_port: 443, server_ports: "20000:40000", hop_interval: "30s",
        sni: "", password: "", obfs_password: "", uuid: "", path: "/",
        up_mbps: 100, down_mbps: 100, fingerprint: "chrome",
        reality_public_key: "", reality_short_id: "", notes: "",
      };
      activeSheet = "editor";
      renderSheet();
    });

    document.getElementById("btnPingAll")?.addEventListener("click", async () => {
      if (pingingProxies) return;
      pingingProxies = true;
      renderSheet();
      try {
        const res = await api("/api/proxies/ping", "POST");
        showToast(res.message || "Замер задержки выполнен");
      } catch (e) { showToast(e.message, "warn"); }
      finally { pingingProxies = false; render(); }
    });

    panel.querySelectorAll("[data-pick-srv]").forEach((el) => {
      el.addEventListener("click", async () => {
        const tag = el.dataset.pickSrv;
        closeSheet();
        if (state.status.clash_api_up) {
          try {
            const res = await api("/api/outbound/select", "POST", { tag });
            showToast(res.message);
            render();
          } catch (err) { showToast(err.message, "err"); }
        } else if (tag !== "proxy-auto") {
          const next = structuredClone(state.profiles_file);
          next.default_profile_id = tag;
          await saveProfiles(next, true);
        }
      });
    });

    panel.querySelectorAll("[data-srv-toggle]").forEach((btn) => {
      btn.addEventListener("click", async (e) => {
        e.stopPropagation();
        const id = btn.dataset.srvToggle;
        const next = structuredClone(state.profiles_file);
        const item = next.profiles.find((p) => p.id === id);
        if (item) item.enabled = !item.enabled;
        await saveProfiles(next, false);
      });
    });

    panel.querySelectorAll("[data-srv-edit]").forEach((btn) => {
      btn.addEventListener("click", (e) => {
        e.stopPropagation();
        const found = (state.profiles_file?.profiles || []).find((p) => p.id === btn.dataset.srvEdit);
        if (found) {
          editorIsNew = false;
          editorProfile = structuredClone(found);
          activeSheet = "editor";
          renderSheet();
        }
      });
    });

    panel.querySelectorAll("[data-srv-del]").forEach((btn) => {
      btn.addEventListener("click", async (e) => {
        e.stopPropagation();
        const id = btn.dataset.srvDel;
        if ((state.profiles_file?.profiles || []).length <= 1) {
          showToast("Нельзя удалить единственный сервер", "err");
          return;
        }
        const next = structuredClone(state.profiles_file);
        next.profiles = next.profiles.filter((p) => p.id !== id);
        await saveProfiles(next, true);
      });
    });

    // Import sheet
    document.getElementById("btnUriSubmit")?.addEventListener("click", async () => {
      const raw = (document.getElementById("uriTextarea")?.value || "").trim();
      if (!raw) return;
      try {
        const res = await api("/api/profiles/parse-uri", "POST", { uri: raw });
        editorIsNew = true;
        editorProfile = res.profile;
        activeSheet = "editor";
        renderSheet();
      } catch (err) {
        const el = document.getElementById("uriErr");
        if (el) { el.textContent = err.message; el.classList.remove("hidden"); }
      }
    });

    // Editor sheet
    const syncEditor = () => {
      if (!editorProfile) return;
      editorProfile.name = document.getElementById("fName")?.value || "";
      editorProfile.protocol = document.getElementById("fProto")?.value || "hysteria2";
      editorProfile.server = document.getElementById("fServer")?.value || "";
      editorProfile.server_port = parseInt(document.getElementById("fPort")?.value, 10) || 443;
      editorProfile.sni = document.getElementById("fSni")?.value || "";
      editorProfile.notes = document.getElementById("fNotes")?.value || "";
      if (document.getElementById("fPass")) editorProfile.password = document.getElementById("fPass").value;
      if (document.getElementById("fObfs")) editorProfile.obfs_password = document.getElementById("fObfs").value;
      if (document.getElementById("fPorts")) editorProfile.server_ports = document.getElementById("fPorts").value;
      if (document.getElementById("fHop")) editorProfile.hop_interval = document.getElementById("fHop").value;
      if (document.getElementById("fUp")) editorProfile.up_mbps = parseInt(document.getElementById("fUp").value, 10) || 0;
      if (document.getElementById("fDown")) editorProfile.down_mbps = parseInt(document.getElementById("fDown").value, 10) || 0;
      if (document.getElementById("fUuid")) editorProfile.uuid = document.getElementById("fUuid").value;
      if (document.getElementById("fPath")) editorProfile.path = document.getElementById("fPath").value;
      if (document.getElementById("fPbk")) editorProfile.reality_public_key = document.getElementById("fPbk").value;
      if (document.getElementById("fSid")) editorProfile.reality_short_id = document.getElementById("fSid").value;
      if (document.getElementById("fFp")) editorProfile.fingerprint = document.getElementById("fFp").value;
    };

    document.getElementById("fProto")?.addEventListener("change", () => { syncEditor(); renderSheet(); });
    document.getElementById("btnSaveServer")?.addEventListener("click", async () => {
      syncEditor();
      const p = editorProfile;
      p.name = p.name.trim();
      p.server = p.server.trim();
      p.sni = p.sni.trim();
      p.server_ports = (p.server_ports || "").trim().replace(/-/g, ":");
      p.hop_interval = (p.hop_interval || "").trim();
      const errEl = document.getElementById("fErr");
      const fail = (msg) => { if (errEl) { errEl.textContent = msg; errEl.classList.remove("hidden"); } };
      if (!p.name) return fail("Укажи название.");
      if (!p.server) return fail("Укажи адрес сервера.");
      if (!Number.isInteger(p.server_port) || p.server_port < 1 || p.server_port > 65535) return fail("Порт должен быть от 1 до 65535.");
      if (!p.sni) p.sni = p.server;
      if (p.protocol === "hysteria2") {
        if (!(p.password || "").trim()) return fail("Укажи пароль Hysteria 2.");
        if (p.server_ports) {
          const m = /^(\d+):(\d+)$/.exec(p.server_ports);
          const p1 = m ? parseInt(m[1], 10) : 0;
          const p2 = m ? parseInt(m[2], 10) : 0;
          if (!m || p1 < 1 || p2 > 65535 || p1 > p2) return fail("Диапазон портов вида 20000:40000.");
        }
        if (p.hop_interval && !/^\d+(ms|s|m|h)$/.test(p.hop_interval)) return fail("Интервал вида 30s или 1m.");
        if (p.up_mbps < 0 || p.down_mbps < 0) return fail("Скорость не может быть отрицательной.");
      } else if (p.protocol === "anytls") {
        if (!(p.password || "").trim()) return fail("Укажи пароль AnyTLS.");
      } else if (p.protocol === "vless_httpupgrade") {
        if (!(p.uuid || "").trim()) return fail("Укажи UUID для VLESS.");
      } else if (p.protocol === "vless_reality") {
        if (!(p.uuid || "").trim()) return fail("Укажи UUID для VLESS.");
        if (!(p.reality_public_key || "").trim()) return fail("Укажи Public Key (pbk).");
      }

      const existingIds = new Set((state.profiles_file?.profiles || []).map((x) => x.id));
      if (editorIsNew && (!p.id || existingIds.has(p.id))) {
        const slug = p.name.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "").slice(0, 20) || "server";
        let cand = `${slug}-${Math.floor(100 + Math.random() * 900)}`;
        while (existingIds.has(cand)) cand = `${slug}-${Math.floor(1000 + Math.random() * 9000)}`;
        p.id = cand;
      }
      const next = structuredClone(state.profiles_file);
      if (editorIsNew) {
        next.profiles.push(p);
        if (next.profiles.length === 1) next.default_profile_id = p.id;
      } else {
        const idx = next.profiles.findIndex((x) => x.id === p.id);
        if (idx >= 0) next.profiles[idx] = p;
      }
      activeSheet = "servers";
      await saveProfiles(next, false);
    });

    // Update sheet
    document.getElementById("btnCheckUpdate")?.addEventListener("click", async () => {
      state.checking_update = true; renderSheet();
      try {
        const res = await api("/api/update/check", "POST");
        if (res.message) showToast(res.message);
      } catch (e) { showToast(e.message, "err"); }
      finally { render(); }
    });
    document.getElementById("btnInstallUpdate")?.addEventListener("click", async () => {
      state.installing_update = true; renderSheet();
      try {
        const res = await api("/api/update/install", "POST");
        if (res.message) showToast(res.message);
      } catch (e) { showToast(e.message, "err"); }
      finally { state.installing_update = false; render(); }
    });

    // Diagnostics sheet
    document.getElementById("btnRunDiag")?.addEventListener("click", async () => {
      state.running_transport_test = true;
      state.transport_test_output = "Проверяем включённые серверы (10–30 секунд)…\n";
      renderSheet();
      try {
        await api("/api/diagnostics/test-transports", "POST");
      } catch (e) { showToast(e.message, "err"); }
      finally { renderSheet(); }
    });

    // Logs sheet
    document.getElementById("btnRefreshLogs")?.addEventListener("click", refreshLogs);
    document.getElementById("btnCopyLogs")?.addEventListener("click", async () => {
      try {
        await navigator.clipboard.writeText(logsText);
        showToast("Логи скопированы");
      } catch (_) { showToast("Не удалось скопировать", "err"); }
    });

    // Reset sheet
    document.getElementById("btnConfirmReset")?.addEventListener("click", async () => {
      closeSheet();
      await withBusy("Восстанавливаем сеть…", async () => {
        const res = await api("/api/emergency-reset", "POST");
        showToast(res.message);
      });
    });
  }

  // ==================== ACTIONS ====================
  async function withBusy(label, fn) {
    localBusy = true;
    localBusyText = label;
    render();
    try {
      await fn();
    } catch (e) {
      showToast(e.message, "err");
    } finally {
      localBusy = false;
      localBusyText = "";
      render();
    }
  }

  async function selectRoutingMode(mode) {
    await withBusy(state.status.vpn_running ? "Переключаем режим и перезапускаем…" : "Сохраняем режим…", async () => {
      const res = await api("/api/mode/select", "POST", { mode });
      if (!rulesDirty) {
        rulesDraft = structuredClone(state.rules);
      } else if (rulesDraft) {
        rulesDraft.routing_mode = mode;
      }
      rulesSubTab = "domains";
      showToast(res.message);
      if (activeTab === "traffic" && state.status.clash_api_up) {
        await refreshConnections();
      }
    });
  }

  async function saveProfiles(pf, resetCache) {
    await withBusy("Сохраняем серверы…", async () => {
      const res = await api("/api/profiles/save", "POST", { profiles_file: pf, reset_cache: resetCache });
      showToast(res.message);
    });
  }

  async function refreshConnections() {
    try {
      const data = await api("/api/connections");
      connections = data.connections || [];
      if (state) {
        state.download_total = data.downloadTotal || 0;
        state.upload_total = data.uploadTotal || 0;
      }
      if (activeTab === "traffic" && !onboardingActive) {
        // Surgical update so search input never loses focus!
        const listEl = document.getElementById("connList");
        if (listEl) listEl.innerHTML = buildTrafficListHtml();
        const vpnCnt = connections.filter((c) => !(c.chains || []).includes("direct")).length;
        const cAll = document.getElementById("cntAll");
        const cVpn = document.getElementById("cntVpn");
        const cDir = document.getElementById("cntDir");
        const tot = document.getElementById("connTotals");
        if (cAll) cAll.textContent = String(connections.length);
        if (cVpn) cVpn.textContent = String(vpnCnt);
        if (cDir) cDir.textContent = String(connections.length - vpnCnt);
        if (tot) tot.textContent = `↓ ${formatBytes(state.download_total)} · ↑ ${formatBytes(state.upload_total)}`;
      }
    } catch (_) {}
  }

  async function refreshLogs() {
    try {
      const data = await api("/api/diagnostics/logs");
      logsText = data.logs || "";
      if (activeSheet === "logs") renderSheet();
    } catch (_) {}
  }

  // ==================== MAIN RENDER & BINDING ====================
  function render() {
    if (!state) return;
    hideInfoPopover();
    updateShellVisuals();
    const root = document.getElementById("screenRoot");
    if (onboardingActive) {
      root.className = "screen-root is-onboarding";
      root.innerHTML = renderOnboarding();
    } else {
      root.className = "screen-root";
      if (activeTab === "vpn") root.innerHTML = renderVpnScreen();
      else if (activeTab === "rules") root.innerHTML = renderRulesScreen();
      else if (activeTab === "traffic") root.innerHTML = renderTrafficScreen();
      else if (activeTab === "more") root.innerHTML = renderMoreScreen();
    }
    bindScreenEvents();
    renderSheet();
  }

  function bindScreenEvents() {
    // Onboarding bindings
    document.getElementById("btnStartAutoSetup")?.addEventListener("click", async () => {
      setupRunning = true;
      render();
      try {
        const res = await api("/api/elevate", "POST");
        setupDone = true;
        showToast(res.message || "Система настроена");
      } catch (err) {
        showToast(err.message, "err");
      } finally {
        setupRunning = false;
        render();
      }
    });
    document.getElementById("btnObNext1")?.addEventListener("click", () => { onboardingStep = 2; render(); });
    document.getElementById("btnObSkipAll")?.addEventListener("click", () => { onboardingStep = 2; render(); });
    document.querySelectorAll("[data-ob-mode]").forEach((el) => {
      el.addEventListener("click", async () => {
        const mode = el.dataset.obMode;
        if (mode !== currentMode()) {
          await selectRoutingMode(mode);
        }
      });
    });
    document.getElementById("btnObBack2")?.addEventListener("click", () => { onboardingStep = 1; render(); });
    document.getElementById("btnObNext2")?.addEventListener("click", () => { onboardingStep = 3; render(); });
    document.getElementById("btnObBack3")?.addEventListener("click", () => { onboardingStep = 2; render(); });
    document.getElementById("btnObPaste")?.addEventListener("click", async () => {
      try {
        const txt = await navigator.clipboard.readText();
        const inp = document.getElementById("obUriInput");
        if (inp && txt) { inp.value = txt.trim(); showToast("Ссылка вставлена"); }
      } catch (_) { showToast("Вставь ссылку через ⌘V / Ctrl+V", "warn"); }
    });
    const finishOnboarding = async () => {
      await api("/api/onboarding/complete", "POST").catch(() => {});
      onboardingActive = false;
      activeTab = "vpn";
      render();
    };
    document.getElementById("btnObSkip")?.addEventListener("click", finishOnboarding);
    document.getElementById("btnObFinish")?.addEventListener("click", async () => {
      const raw = (document.getElementById("obUriInput")?.value || "").trim();
      if (raw) {
        try {
          const parsed = await api("/api/profiles/parse-uri", "POST", { uri: raw });
          const next = structuredClone(state.profiles_file || { default_profile_id: "", profiles: [] });
          next.profiles.push(parsed.profile);
          if (!next.default_profile_id) next.default_profile_id = parsed.profile.id;
          await api("/api/profiles/save", "POST", { profiles_file: next, reset_cache: false });
          showToast(`Добавлен сервер: ${parsed.profile.name}`);
        } catch (err) {
          const errEl = document.getElementById("obUriErr");
          if (errEl) { errEl.textContent = err.message; errEl.classList.remove("hidden"); }
          return;
        }
      }
      await finishOnboarding();
    });

    // Main VPN bindings
    document.getElementById("btnQuickSetup")?.addEventListener("click", () => {
      onboardingActive = true;
      onboardingStep = 1;
      setupDone = false;
      render();
    });
    document.getElementById("btnOrb")?.addEventListener("click", async () => {
      const st = state.status;
      if (!st.is_admin) {
        onboardingActive = true;
        onboardingStep = 1;
        render();
        return;
      }
      if (!st.vpn_running && !(state.profiles_file?.profiles || []).some((p) => p.enabled)) {
        showToast("Сначала добавь сервер", "warn");
        activeSheet = "servers";
        renderSheet();
        return;
      }
      await withBusy(st.vpn_running ? "Останавливаем VPN…" : "Подключаемся…", async () => {
        const res = await api("/api/vpn/toggle", "POST");
        const warn = !state.status.vpn_running && state.status.killswitch_enabled;
        showToast(res.message, warn ? "warn" : "ok");
      });
    });

    document.getElementById("cardModePicker")?.addEventListener("click", (e) => {
      if (e.target.closest(".info-btn")) return;
      activeSheet = "mode";
      renderSheet();
    });
    document.getElementById("cardServerPicker")?.addEventListener("click", () => {
      activeSheet = "servers";
      renderSheet();
    });
    document.getElementById("btnCheckIp")?.addEventListener("click", async () => {
      state.checking_ip = true;
      render();
      try {
        const res = await api("/api/ip/check", "POST");
        if (res.message) showToast(res.message, "warn");
        else if (state.ip_result?.ip) showToast(`Внешний IP: ${state.ip_result.ip}`);
      } catch (e) { showToast(e.message, "err"); }
      finally { render(); }
    });
    document.getElementById("btnCopyIp")?.addEventListener("click", async () => {
      if (!state.ip_result?.ip) {
        document.getElementById("btnCheckIp")?.click();
        return;
      }
      try {
        await navigator.clipboard.writeText(state.ip_result.ip);
        showToast(`Скопировано: ${state.ip_result.ip}`);
      } catch (_) {}
    });
    document.getElementById("btnToggleKs")?.addEventListener("click", async () => {
      const enable = !state.status.killswitch_enabled;
      await withBusy(enable ? "Включаем Kill Switch…" : "Отключаем Kill Switch…", async () => {
        const res = await api("/api/killswitch", "POST", { enable });
        showToast(res.message, enable && !state.status.vpn_running ? "warn" : "ok");
      });
    });
    document.getElementById("btnQuickReset")?.addEventListener("click", () => {
      activeSheet = "reset";
      renderSheet();
    });

    // Rules bindings
    document.getElementById("btnRulesSwitchMode")?.addEventListener("click", () => {
      activeSheet = "mode";
      renderSheet();
    });
    document.getElementById("rulesSeg")?.addEventListener("click", (e) => {
      const b = e.target.closest(".seg-item");
      if (!b) return;
      rulesSubTab = b.dataset.rsub;
      render();
    });

    const addDomainFn = async () => {
      const inp = document.getElementById("inpNewDomain");
      const raw = (inp?.value || "").trim();
      if (!raw) return;
      try {
        const res = await api("/api/rules/normalize", "POST", { input: raw });
        const draft = ensureRulesDraft();
        const isSel = draft.routing_mode !== "global";
        if (res.kind === "ip") {
          const arr = isSel ? draft.vpn_ip_cidrs : draft.global_bypass.bypass_ip_cidrs;
          if (!arr.includes(res.value)) {
            arr.unshift(res.value);
            if (isSel) draft.direct_ip_cidrs = draft.direct_ip_cidrs.filter((x) => x !== res.value);
            rulesDirty = true;
            showToast(`Добавлен IP ${res.value} — нажми «Применить»`);
          }
        } else if (res.value) {
          const arr = isSel ? draft.vpn_domain_suffixes : draft.global_bypass.bypass_domain_suffixes;
          if (!arr.includes(res.value)) {
            arr.unshift(res.value);
            if (isSel) draft.direct_domain_suffixes = draft.direct_domain_suffixes.filter((x) => x !== res.value);
            rulesDirty = true;
          }
        }
        render();
      } catch (err) { showToast(err.message, "err"); }
    };
    document.getElementById("btnAddDomain")?.addEventListener("click", addDomainFn);
    document.getElementById("inpNewDomain")?.addEventListener("keydown", (e) => { if (e.key === "Enter") addDomainFn(); });

    const bindKeywordInputs = () => {
      const addKwFn = () => {
        const kw = (document.getElementById("newKeyword")?.value || "").trim().toLowerCase();
        if (!kw) return;
        const draft = ensureRulesDraft();
        const arr = draft.routing_mode === "global" ? draft.global_bypass.bypass_domain_keywords : draft.vpn_domain_keywords;
        if (!arr.includes(kw)) { arr.push(kw); rulesDirty = true; }
        render();
      };
      document.getElementById("btnAddKeyword")?.addEventListener("click", addKwFn);
      document.getElementById("newKeyword")?.addEventListener("keydown", (e) => { if (e.key === "Enter") addKwFn(); });
    };
    bindKeywordInputs();

    document.getElementById("rulesSearchInput")?.addEventListener("input", (e) => {
      rulesSearch = e.target.value;
      const box = document.getElementById("rulesDomainLists");
      if (box) {
        box.innerHTML = buildRulesDomainsHtml(ensureRulesDraft());
        bindKeywordInputs();
      }
    });

    const addProcess = (raw) => {
      const cleaned = String(raw || "").trim().replace(/^["']+|["']+$/g, "").trim();
      const parts = cleaned.split(/[\\/]/);
      const name = (parts[parts.length - 1] || "").trim();
      if (!name) return;
      const draft = ensureRulesDraft();
      const names = draft.routing_mode === "global" ? draft.global_bypass.bypass_process_names : draft.vpn_process_names;
      if (names.some((p) => p.toLowerCase() === name.toLowerCase())) {
        showToast("Программа уже в списке: " + name, "warn");
        return;
      }
      names.unshift(name);
      rulesDirty = true;
      render();
      showToast(`Добавлено: ${name} — нажми «Применить»`);
    };
    document.getElementById("btnAddApp")?.addEventListener("click", () => addProcess(document.getElementById("newAppName")?.value));
    document.getElementById("newAppName")?.addEventListener("keydown", (e) => { if (e.key === "Enter") addProcess(e.target.value); });
    document.getElementById("btnPickExe")?.addEventListener("click", async (e) => {
      const btn = e.currentTarget;
      if (btn.disabled) return;
      btn.disabled = true;
      try {
        const res = await api("/api/rules/pick-exe", "POST");
        addProcess(res.name);
      } catch (err) { showToast(err.message, "err"); }
      finally { btn.disabled = false; }
    });

    const addDirectFn = async () => {
      const raw = (document.getElementById("inpNewDirect")?.value || "").trim();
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
      } catch (err) { showToast(err.message, "err"); }
    };
    document.getElementById("btnAddDirect")?.addEventListener("click", addDirectFn);
    document.getElementById("inpNewDirect")?.addEventListener("keydown", (e) => { if (e.key === "Enter") addDirectFn(); });

    document.getElementById("btnUpdateRuleSets")?.addEventListener("click", async () => {
      state.updating_rule_sets = true;
      render();
      try {
        const res = await api("/api/rulesets/update", "POST");
        showToast(res.message);
      } catch (err) { showToast(err.message, "err"); }
      finally { render(); }
    });

    // Delegated clicks inside Rules & Traffic screens
    const root = document.getElementById("screenRoot");
    if (activeTab === "rules") {
      root.onclick = (e) => {
        const btn = e.target.closest("button");
        if (!btn) return;
        const draft = ensureRulesDraft();
        const isSel = draft.routing_mode !== "global";
        if (btn.dataset.delCidr) {
          if (isSel) draft.vpn_ip_cidrs = draft.vpn_ip_cidrs.filter((x) => x !== btn.dataset.delCidr);
          else draft.global_bypass.bypass_ip_cidrs = draft.global_bypass.bypass_ip_cidrs.filter((x) => x !== btn.dataset.delCidr);
          rulesDirty = true; render();
        } else if (btn.dataset.delSuffix) {
          if (isSel) draft.vpn_domain_suffixes = draft.vpn_domain_suffixes.filter((x) => x !== btn.dataset.delSuffix);
          else draft.global_bypass.bypass_domain_suffixes = draft.global_bypass.bypass_domain_suffixes.filter((x) => x !== btn.dataset.delSuffix);
          rulesDirty = true; render();
        } else if (btn.dataset.delExact) {
          if (isSel) draft.vpn_domains = draft.vpn_domains.filter((x) => x !== btn.dataset.delExact);
          else draft.global_bypass.bypass_domains = draft.global_bypass.bypass_domains.filter((x) => x !== btn.dataset.delExact);
          rulesDirty = true; render();
        } else if (btn.dataset.delKw) {
          if (isSel) draft.vpn_domain_keywords = draft.vpn_domain_keywords.filter((x) => x !== btn.dataset.delKw);
          else draft.global_bypass.bypass_domain_keywords = draft.global_bypass.bypass_domain_keywords.filter((x) => x !== btn.dataset.delKw);
          rulesDirty = true; render();
        } else if (btn.dataset.delApp) {
          if (isSel) draft.vpn_process_names = draft.vpn_process_names.filter((x) => x !== btn.dataset.delApp);
          else draft.global_bypass.bypass_process_names = draft.global_bypass.bypass_process_names.filter((x) => x !== btn.dataset.delApp);
          rulesDirty = true; render();
        } else if (btn.dataset.delDcidr) {
          draft.direct_ip_cidrs = draft.direct_ip_cidrs.filter((x) => x !== btn.dataset.delDcidr);
          rulesDirty = true; render();
        } else if (btn.dataset.delDdom) {
          draft.direct_domain_suffixes = draft.direct_domain_suffixes.filter((x) => x !== btn.dataset.delDdom);
          rulesDirty = true; render();
        } else if (btn.dataset.toggleRs) {
          const rsId = btn.dataset.toggleRs;
          const arr = isSel ? draft.enabled_rule_sets : draft.global_bypass.bypass_rule_sets;
          const idx = arr.indexOf(rsId);
          if (idx >= 0) arr.splice(idx, 1);
          else arr.push(rsId);
          rulesDirty = true; render();
        }
      };
    } else if (activeTab === "traffic") {
      root.onclick = async (e) => {
        const btn = e.target.closest("[data-route-target]");
        if (!btn) return;
        const target = btn.dataset.routeTarget;
        const action = btn.dataset.routeAct;
        await withBusy("Применяем правило…", async () => {
          const res = await api("/api/rules/route-target", "POST", { target, action });
          if (!rulesDirty) rulesDraft = structuredClone(state.rules);
          const prevRules = res.prev_rules;
          showToast(res.message, "ok", prevRules ? async () => {
            await withBusy("Откатываем правило…", async () => {
              await api("/api/rules/save", "POST", prevRules);
              if (!rulesDirty) rulesDraft = structuredClone(state.rules);
              showToast("Изменение отменено");
              await refreshConnections();
            });
          } : null);
          await refreshConnections();
        });
      };
    } else {
      root.onclick = null;
    }

    // Traffic header controls
    document.getElementById("connSeg")?.addEventListener("click", (e) => {
      const b = e.target.closest(".seg-item");
      if (!b) return;
      connFilter = b.dataset.cf;
      render();
    });
    document.getElementById("connSearchInput")?.addEventListener("input", (e) => {
      connSearch = e.target.value;
      const listEl = document.getElementById("connList");
      if (listEl) listEl.innerHTML = buildTrafficListHtml();
    });
    document.getElementById("btnConnPause")?.addEventListener("click", () => { connPaused = !connPaused; render(); });
    document.getElementById("btnConnRefresh")?.addEventListener("click", () => refreshConnections());

    // More bindings
    document.getElementById("toggleAutoConnect")?.addEventListener("click", async () => {
      const next = { ...(state.preferences || {}), auto_connect: !state.preferences?.auto_connect };
      try {
        await api("/api/preferences/save", "POST", next);
        render();
        showToast(next.auto_connect ? "Автоподключение включено" : "Автоподключение выключено");
      } catch (e) { showToast(e.message, "err"); }
    });
    document.getElementById("themeSeg")?.addEventListener("click", (e) => {
      const b = e.target.closest("[data-theme-pref]");
      if (!b) return;
      themePref = b.dataset.themePref;
      localStorage.setItem("skrepa_theme", themePref);
      applyTheme();
      render();
    });
    document.getElementById("rowUpdate")?.addEventListener("click", () => { activeSheet = "update"; renderSheet(); });
    document.getElementById("rowDiag")?.addEventListener("click", () => { activeSheet = "diag"; renderSheet(); });
    document.getElementById("rowLogs")?.addEventListener("click", () => {
      activeSheet = "logs";
      renderSheet();
      refreshLogs();
    });
    document.getElementById("rowOnboarding")?.addEventListener("click", () => {
      onboardingActive = true;
      onboardingStep = 1;
      setupDone = !!state.status.is_admin;
      render();
    });
    document.querySelectorAll("[data-faq]").forEach((b) => {
      b.addEventListener("click", () => {
        const idx = Number(b.dataset.faq);
        openFaq = openFaq === idx ? -1 : idx;
        render();
      });
    });
    document.getElementById("btnMoreReset")?.addEventListener("click", () => { activeSheet = "reset"; renderSheet(); });
  }

  // ==================== STATIC SHELL LISTENERS ====================
  document.getElementById("bottomDock").addEventListener("click", (e) => {
    const btn = e.target.closest(".dock-btn");
    if (!btn) return;
    const nextTab = btn.dataset.tab;
    if (nextTab === activeTab && !onboardingActive) return;
    onboardingActive = false;
    activeSheet = null;
    activeTab = nextTab;
    if (activeTab === "rules" && !rulesDirty && state?.rules) {
      rulesDraft = structuredClone(state.rules);
    }
    render();
    if (activeTab === "traffic" && state?.status?.clash_api_up) refreshConnections();
  });

  document.getElementById("sheetBackdrop").addEventListener("click", (e) => {
    if (e.target.id === "sheetBackdrop") closeSheet();
  });

  document.getElementById("btnDiscardRules").addEventListener("click", () => {
    rulesDraft = structuredClone(state.rules);
    rulesDirty = false;
    render();
    showToast("Изменения отменены");
  });

  document.getElementById("btnApplyRules").addEventListener("click", async () => {
    const draft = ensureRulesDraft();
    const label = state.status.vpn_running ? "Применяем правила и обновляем туннель…" : "Сохраняем правила…";
    await withBusy(label, async () => {
      const res = await api("/api/rules/save", "POST", draft);
      rulesDirty = false;
      rulesDraft = structuredClone(state.rules);
      showToast(res.message);
    });
  });

  // ==================== LIVE 1s TIMER (SURGICAL, NO FULL RE-RENDER!) ====================
  setInterval(() => {
    if (!state || onboardingActive || activeTab !== "vpn") return;
    if (state.status.vpn_running && !localBusy && !state.is_busy) {
      const sub = document.getElementById("heroSubLabel");
      if (sub) sub.textContent = `Сессия ${formatDuration(state.vpn_started_at)}`;
    }
  }, 1000);

  // ==================== BACKGROUND POLLING ====================
  async function poll() {
    try {
      const prevVpn = state?.status?.vpn_running;
      const prevApi = state?.status?.clash_api_up;
      const prevKey = state ? JSON.stringify([
        state.status, state.active_outbound_tag, state.available_outbounds,
        state.ip_result?.ip, state.is_busy, state.checking_ip,
        state.update_info?.latest_version, state.update_info?.has_update,
        state.rules?.routing_mode,
      ]) : "";

      const snap = await api("/api/state");

      const nextKey = JSON.stringify([
        snap.status, snap.active_outbound_tag, snap.available_outbounds,
        snap.ip_result?.ip, snap.is_busy, snap.checking_ip,
        snap.update_info?.latest_version, snap.update_info?.has_update,
        snap.rules?.routing_mode,
      ]);

      // Surgical speed readout update on VPN tab without touching DOM structure
      if (!onboardingActive && activeTab === "vpn" && snap.status.vpn_running && !localBusy && !snap.is_busy) {
        const sd = document.getElementById("spdDown");
        const su = document.getElementById("spdUp");
        if (sd) sd.textContent = `↓ ${formatSpeed(snap.download_bps)}`;
        if (su) su.textContent = `↑ ${formatSpeed(snap.upload_bps)}`;
      }

      const sheetOpen = activeSheet !== null;
      const inputFocused = ["INPUT", "TEXTAREA", "SELECT"].includes(document.activeElement?.tagName);
      if (prevKey !== nextKey && !sheetOpen && !inputFocused && !onboardingActive) {
        if (activeTab === "vpn" || activeTab === "more") render();
        else if (activeTab === "traffic" && (prevVpn !== snap.status.vpn_running || prevApi !== snap.status.clash_api_up)) {
          if (!snap.status.vpn_running) connections = [];
          render();
        }
      }

      if (activeTab === "traffic" && !connPaused && snap.status.clash_api_up && !onboardingActive) {
        await refreshConnections();
      }
      if (activeSheet === "diag" && snap.running_transport_test === false) {
        const box = document.getElementById("diagOutputBox");
        if (box && snap.transport_test_output) box.textContent = snap.transport_test_output;
      }
    } catch (_) {}
    setTimeout(poll, 2500);
  }

  (async () => {
    try {
      const snap = await api("/api/state");
      applySnapshot(snap);
      render();
    } catch (err) {
      showToast("Ошибка загрузки: " + err.message, "err");
    }
    setTimeout(poll, 2500);
  })();
})();
