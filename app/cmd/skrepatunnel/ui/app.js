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
      badge: "VLESS",
      desc: "Работает через CDN. Запасной канал, если заблокирован IP сервера.",
    },
    vless_reality: {
      name: "VLESS + REALITY (TCP 443)",
      badge: "REALITY",
      desc: "VLESS + REALITY на TCP 443. Требует Public Key и Short ID.",
    },
  };

  /* ==================== CRISP SVG ICONS (EXPLICIT SIZES) ==================== */
  const ICONS = {
    gear: `<svg width="18" height="18" viewBox="0 0 24 24" fill="currentColor"><path d="M19.14 12.94c.04-.31.06-.63.06-.94s-.02-.63-.06-.94l2.03-1.58a.49.49 0 0 0 .12-.61l-1.92-3.32a.49.49 0 0 0-.59-.22l-2.39.96a7.03 7.03 0 0 0-1.62-.94l-.36-2.54a.48.48 0 0 0-.48-.41h-3.84a.48.48 0 0 0-.48.41l-.36 2.54c-.59.24-1.13.57-1.62.94l-2.39-.96a.49.49 0 0 0-.59.22L2.74 8.87a.48.48 0 0 0 .12.61l2.03 1.58c-.04.31-.06.63-.06.94s.02.63.06.94l-2.03 1.58a.49.49 0 0 0-.12.61l1.92 3.32c.12.22.37.29.59.22l2.39-.96c.5.38 1.03.7 1.62.94l.36 2.54c.05.24.24.41.48.41h3.84c.24 0 .44-.17.48-.41l.36-2.54c.59-.24 1.13-.56 1.62-.94l2.39.96c.22.08.47 0 .59-.22l1.92-3.32a.49.49 0 0 0-.12-.61l-2.01-1.58ZM12 15.6A3.6 3.6 0 1 1 12 8.4a3.6 3.6 0 0 1 0 7.2Z"/></svg>`,
    plus: `<svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round"><line x1="12" y1="5" x2="12" y2="19"/><line x1="5" y1="12" x2="19" y2="12"/></svg>`,
    plusSm: `<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round"><line x1="12" y1="5" x2="12" y2="19"/><line x1="5" y1="12" x2="19" y2="12"/></svg>`,
    back: `<svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><polyline points="15 18 9 12 15 6"/></svg>`,
    chevRight: `<svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="9 18 15 12 9 6"/></svg>`,
    chevUpDown: `<svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="7 15 12 20 17 15"/><polyline points="7 9 12 4 17 9"/></svg>`,
    check: `<svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"><polyline points="20 6 9 17 4 12"/></svg>`,
    close: `<svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round"><line x1="18" y1="6" x2="6" y2="18"/><line x1="6" y1="6" x2="18" y2="18"/></svg>`,
    edit: `<svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><path d="M12 20h9"/><path d="M16.5 3.5a2.12 2.12 0 1 1 3 3L7 19l-4 1 1-4Z"/></svg>`,
    refresh: `<svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="23 4 23 10 17 10"/><path d="M20.49 15a9 9 0 1 1-2.12-9.36L23 10"/></svg>`,
    lock: `<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="4" y="11" width="16" height="10" rx="2.5"/><path d="M8 11V7a4 4 0 0 1 8 0v4"/></svg>`,
    bolt: `<svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><polygon points="13 2 3 14 12 14 11 22 21 10 12 10 13 2"/></svg>`,
    link: `<svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M10 13a5 5 0 0 0 7.54.54l3-3a5 5 0 0 0-7.07-7.07l-1.72 1.71"/><path d="M14 11a5 5 0 0 0-7.54-.54l-3 3a5 5 0 0 0 7.07 7.07l1.71-1.71"/></svg>`,
    pause: `<svg width="12" height="12" viewBox="0 0 24 24" fill="currentColor"><rect x="6" y="4" width="4" height="16" rx="1"/><rect x="14" y="4" width="4" height="16" rx="1"/></svg>`,
    play: `<svg width="12" height="12" viewBox="0 0 24 24" fill="currentColor"><polygon points="6 4 20 12 6 20 6 4"/></svg>`,
    orbShieldOn: `<svg width="40" height="40" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/><path d="m9 12 2 2 4-4"/></svg>`,
    orbShieldConn: `<svg width="40" height="40" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/></svg>`,
    orbLock: `<svg width="38" height="38" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><rect x="4" y="11" width="16" height="10" rx="2.5"/><path d="M8 11V7a4 4 0 0 1 8 0v4"/></svg>`,
    orbPower: `<svg width="38" height="38" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round"><path d="M18.36 6.64a9 9 0 1 1-12.73 0"/><line x1="12" y1="2" x2="12" y2="12"/></svg>`,
  };

  /* ==================== STRUCTURED INFO POPOVERS ==================== */
  const INFO_TIPS = {
    mode: {
      title: "Режим работы",
      lead: "Определяет маршрут по умолчанию:",
      items: [
        { label: "Исключения через VPN", text: "весь трафик напрямую, исключения — через VPN" },
        { label: "Исключения без VPN", text: "весь трафик через VPN, исключения — напрямую" },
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

  const SCREEN_DEPTH = { home: 0, settings: 1, servers: 1, rules: 2, traffic: 2, faq: 2 };

  /* ==================== CLIENT STATE ==================== */
  let state = null;
  let activeScreen = "home"; // home | settings | rules | traffic | servers | faq
  let backFromServers = "home";
  let currentPageEl = null;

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

  let activeSheet = null; // null | update | import | editor | diag | logs | reset
  let editorProfile = null;
  let editorIsNew = true;
  let openFaq = 0;

  let localBusy = false;
  let localBusyText = "";
  let pingingProxies = false;
  let themePref = localStorage.getItem("skrepa_theme") || "auto"; // auto | dark | light
  let orbSizePref = localStorage.getItem("skrepa_orb_size") || "normal"; // sm | normal | lg
  let lastAutoPromptedUpdateVer = "";

  let toastTimer = null;
  let activeUndoFn = null;

  /* ==================== THEME SYNC ==================== */
  const mqLight = window.matchMedia("(prefers-color-scheme: light)");
  function applyTheme() {
    const resolved = themePref === "auto" ? (mqLight.matches ? "light" : "dark") : themePref;
    document.documentElement.setAttribute("data-theme", resolved);
  }
  mqLight.addEventListener?.("change", () => {
    if (themePref === "auto") applyTheme();
  });
  applyTheme();

  function themeLabel(pref) {
    if (pref === "dark") return "Тёмная";
    if (pref === "light") return "Светлая";
    return "Системная";
  }

  function orbSizeLabel(pref) {
    if (pref === "sm") return "Компактный";
    if (pref === "lg") return "Крупный";
    return "Нормальный";
  }

  /* ==================== API & HELPERS ==================== */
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
    bps = Math.max(0, Number(bps || 0));
    const mbps = (bps * 8) / 1_000_000;
    if (mbps >= 1) return `${mbps.toFixed(1)} Мбит/с`;
    const kbps = (bps * 8) / 1000;
    if (kbps >= 10) return `${kbps.toFixed(0)} Кбит/с`;
    return `${formatBytes(bps)}/с`;
  }

  function formatDuration(startedUnix) {
    if (!startedUnix) return "00:00:00";
    const diff = Math.max(0, Math.floor(Date.now() / 1000) - Number(startedUnix));
    const h = String(Math.floor(diff / 3600)).padStart(2, "0");
    const m = String(Math.floor((diff % 3600) / 60)).padStart(2, "0");
    const s = String(diff % 60).padStart(2, "0");
    return `${h}:${m}:${s}`;
  }

  function cloneRules(r) {
    const c = structuredClone(r || {});
    c.routing_mode = c.routing_mode === "global" ? "global" : "selective";
    c.vpn_domains = c.vpn_domains || [];
    c.vpn_domain_suffixes = c.vpn_domain_suffixes || [];
    c.vpn_domain_keywords = c.vpn_domain_keywords || [];
    c.vpn_ip_cidrs = c.vpn_ip_cidrs || [];
    c.vpn_process_names = c.vpn_process_names || [];
    c.direct_domain_suffixes = c.direct_domain_suffixes || [];
    c.direct_ip_cidrs = c.direct_ip_cidrs || [];
    c.enabled_rule_sets = c.enabled_rule_sets || [];
    c.global_bypass = c.global_bypass || {};
    c.global_bypass.bypass_domains = c.global_bypass.bypass_domains || [];
    c.global_bypass.bypass_domain_suffixes = c.global_bypass.bypass_domain_suffixes || [];
    c.global_bypass.bypass_domain_keywords = c.global_bypass.bypass_domain_keywords || [];
    c.global_bypass.bypass_ip_cidrs = c.global_bypass.bypass_ip_cidrs || [];
    c.global_bypass.bypass_process_names = c.global_bypass.bypass_process_names || [];
    c.global_bypass.bypass_rule_sets = c.global_bypass.bypass_rule_sets || [];
    return c;
  }

  function ensureRulesDraft() {
    if (!rulesDraft && state) rulesDraft = cloneRules(state.rules);
    return rulesDraft;
  }

  function currentMode() {
    return (state?.rules?.routing_mode === "global") ? "global" : "selective";
  }

  function modeMeta(mode) {
    if (mode === "global") {
      return {
        title: "Исключения без VPN",
        shortDesc: "Весь трафик → VPN · Исключения → Напрямую",
      };
    }
    return {
      title: "Исключения через VPN",
      shortDesc: "Весь трафик → Напрямую · Исключения → VPN",
    };
  }

  function activeProfileObj() {
    const pf = state?.profiles_file || { default_profile_id: "", profiles: [] };
    const list = pf.profiles || [];
    const activeTag = state?.status?.vpn_running ? state.active_outbound_tag : pf.default_profile_id;

    if (activeTag === "proxy-auto") {
      return { id: "proxy-auto", name: "Автовыбор", badge: "AUTO", endpoint: "Лучший доступный" };
    }
    const found = list.find((p) => p.id === activeTag) || list.find((p) => p.enabled) || list[0];
    if (!found) {
      return { id: "", name: "Добавить сервер", badge: "—", endpoint: "" };
    }
    const proto = PROTOCOLS[found.protocol] || PROTOCOLS.hysteria2;
    const ep = found.server_ports ? `${found.server}:[${found.server_ports}]` : `${found.server}:${found.server_port || 443}`;
    return {
      id: found.id,
      name: found.name || found.id,
      badge: proto.badge,
      endpoint: ep,
      ping: state?.proxy_delays?.[found.id] > 0 ? `${state.proxy_delays[found.id]} ms` : "",
    };
  }

  /* ==================== MULTI-LINE TOAST ==================== */
  function showToast(msg, tone = "ok", undoFn = null) {
    const el = document.getElementById("appToast");
    if (!el) return;
    const dot = tone === "err" ? "var(--w-red)" : tone === "warn" ? "var(--w-orange)" : "var(--w-green)";
    activeUndoFn = undoFn;
    el.innerHTML = `<span style="width:7px;height:7px;border-radius:50%;background:${dot};flex-shrink:0;"></span><span class="toast-msg">${esc(msg)}</span>${undoFn ? `<button type="button" id="btnToastUndo" class="toast-undo">Отменить</button>` : ""}`;
    el.classList.add("show");
    if (undoFn) {
      document.getElementById("btnToastUndo")?.addEventListener("click", () => {
        const fn = activeUndoFn;
        activeUndoFn = null;
        el.classList.remove("show");
        if (fn) fn();
      });
    }
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => el.classList.remove("show"), undoFn ? 4600 : 3200);
  }

  /* ==================== FLOATING MACOS DROPDOWN MENU ==================== */
  const menuBackdrop = document.getElementById("menuBackdrop");
  const glassMenu = document.getElementById("glassMenu");
  let menuOpen = false;

  function closeDropdown() {
    if (!menuOpen) return;
    menuOpen = false;
    menuBackdrop.classList.remove("open");
  }

  function openDropdown(anchorEl, items, align = "right") {
    hideInfoPopover();
    const shell = document.getElementById("appShell");
    const wRect = shell.getBoundingClientRect();
    const aRect = anchorEl.getBoundingClientRect();

    glassMenu.innerHTML = items.map((it, idx) => {
      if (it.sep) return `<div class="menu-sep"></div>`;
      return `
        <button type="button" class="menu-item" data-midx="${idx}">
          <span class="menu-check">${it.selected ? ICONS.check : ""}</span>
          <span class="menu-item-body">
            <span class="menu-item-label">${esc(it.label)}</span>
            ${it.sub ? `<span class="menu-item-sub">${esc(it.sub)}</span>` : ""}
          </span>
        </button>`;
    }).join("");

    glassMenu.style.left = "0px";
    glassMenu.style.top = "0px";
    const mW = Math.max(186, glassMenu.offsetWidth || 210);
    const mH = glassMenu.offsetHeight || 120;

    let left;
    if (align === "center") {
      left = aRect.left - wRect.left + aRect.width / 2 - mW / 2;
      glassMenu.style.transformOrigin = "top center";
    } else {
      left = aRect.right - wRect.left - mW;
      glassMenu.style.transformOrigin = "top right";
    }
    left = Math.max(12, Math.min(wRect.width - mW - 12, left));

    let top = aRect.bottom - wRect.top + 6;
    if (top + mH + 12 > wRect.height) {
      top = Math.max(12, aRect.top - wRect.top - mH - 6);
      glassMenu.style.transformOrigin = align === "center" ? "bottom center" : "bottom right";
    }

    glassMenu.style.left = `${left}px`;
    glassMenu.style.top = `${top}px`;

    glassMenu.querySelectorAll("[data-midx]").forEach((btn) => {
      btn.addEventListener("click", () => {
        const item = items[Number(btn.dataset.midx)];
        closeDropdown();
        if (item && item.onSelect) item.onSelect();
      });
    });

    menuOpen = true;
    requestAnimationFrame(() => menuBackdrop.classList.add("open"));
  }

  menuBackdrop.addEventListener("click", (e) => {
    if (e.target === menuBackdrop) closeDropdown();
  });

  /* ==================== FLOATING INFO POPOVER ==================== */
  let pinnedInfoBtn = null;
  function showInfoPopover(btn) {
    const data = INFO_TIPS[btn?.dataset?.info];
    const pop = document.getElementById("infoPopover");
    const shell = document.getElementById("appShell");
    if (!data || !pop || !shell) return;
    const itemsHtml = (data.items || []).map((it) => `
      <div class="info-pop-item">
        <span class="info-pop-dot"></span>
        <div><strong>${esc(it.label)}</strong><span style="color:var(--w-muted);"> — ${esc(it.text)}</span></div>
      </div>`).join("");
    pop.innerHTML = `
      <div class="info-pop-title">${esc(data.title)}</div>
      ${data.lead ? `<div class="info-pop-lead">${esc(data.lead)}</div>` : ""}
      <div class="info-pop-list">${itemsHtml}</div>
      ${data.note ? `<div class="info-pop-note">${esc(data.note)}</div>` : ""}`;
    const wRect = shell.getBoundingClientRect(), bRect = btn.getBoundingClientRect();
    const popW = Math.min(280, wRect.width - 24);
    pop.style.width = `${popW}px`;
    const left = Math.max(12, Math.min(wRect.width - popW - 12, bRect.left - wRect.left + bRect.width / 2 - popW / 2));
    pop.style.left = `${left}px`;
    pop.style.top = "0px";
    const popH = pop.offsetHeight || 130;
    const topBelow = bRect.bottom - wRect.top + 8, topAbove = bRect.top - wRect.top - popH - 8;
    pop.style.top = `${topBelow + popH + 12 > wRect.height ? Math.max(12, topAbove) : topBelow}px`;
    pop.classList.add("show");
  }

  function hideInfoPopover() {
    document.getElementById("infoPopover")?.classList.remove("show");
    if (pinnedInfoBtn) { pinnedInfoBtn.classList.remove("active"); pinnedInfoBtn = null; }
  }

  const appShellEl = document.getElementById("appShell");
  appShellEl.addEventListener("mouseover", (e) => {
    const btn = e.target.closest(".info-btn");
    if (btn && !pinnedInfoBtn && !menuOpen) showInfoPopover(btn);
  });
  appShellEl.addEventListener("mouseout", (e) => {
    const btn = e.target.closest(".info-btn");
    if (btn && !pinnedInfoBtn) hideInfoPopover();
  });
  appShellEl.addEventListener("click", (e) => {
    const btn = e.target.closest(".info-btn");
    if (btn) {
      e.stopPropagation();
      if (pinnedInfoBtn === btn) hideInfoPopover();
      else { hideInfoPopover(); pinnedInfoBtn = btn; btn.classList.add("active"); showInfoPopover(btn); }
      return;
    }
    if (pinnedInfoBtn) hideInfoPopover();
  });

  /* ==================== SNAPSHOT & AUTO-UPDATE POPUP ==================== */
  function applySnapshot(snap) {
    const prevUpdateVer = state?.update_info?.has_update ? state.update_info.latest_version : "";
    state = snap;
    if (!rulesDirty) {
      rulesDraft = cloneRules(snap.rules);
    }

    // Decide whether to show first-run onboarding once on startup
    if (!onboardingChecked) {
      onboardingChecked = true;
      const profilesCount = (snap.profiles_file?.profiles || []).length;
      if (!snap.rules?.onboarding_completed && (!snap.status?.is_admin || profilesCount === 0)) {
        onboardingActive = true;
        onboardingStep = !snap.status?.is_admin ? 1 : 2;
      }
    }

    // Auto-open Update Bottom Sheet whenever startup or 24h check discovers a newer GitHub Release
    const upd = snap.update_info;
    if (upd?.has_update && upd.latest_version && upd.latest_version !== lastAutoPromptedUpdateVer && !onboardingActive) {
      if (prevUpdateVer !== upd.latest_version && !activeSheet) {
        lastAutoPromptedUpdateVer = upd.latest_version;
        activeSheet = "update";
        renderSheet();
      }
    }
  }

  function updateShellChrome() {
    if (!state) return;
    const st = state.status;
    const busy = localBusy || state.is_busy;
    const ksLock = !st.vpn_running && !busy && st.killswitch_enabled;

    const aurora = document.getElementById("appAurora");
    if (activeScreen !== "home" || onboardingActive) {
      aurora.className = "aurora-bg aurora-subtle";
    } else {
      aurora.className = "aurora-bg " + (
        busy ? "aurora-connecting" :
        st.vpn_running ? "aurora-on" :
        ksLock ? "aurora-ks" : "aurora-off"
      );
    }
    document.getElementById("dirtyPill").classList.toggle("show", activeScreen === "rules" && rulesDirty && !onboardingActive);
  }

  /* ==================== PAGE TEMPLATES ==================== */
  function subNavBar(title, backTo, rightHtml = "") {
    return `
      <div class="sub-navbar">
        <button type="button" data-go="${backTo}" data-dir="pop" class="nav-back-btn" title="Назад">${ICONS.back}</button>
        <div class="sub-title">${esc(title)}</div>
        <div class="sub-right">${rightHtml}</div>
      </div>`;
  }

  function renderHomeHtml() {
    const st = state.status;
    const busy = localBusy || state.is_busy;
    const isOn = st.vpn_running;
    const ks = st.killswitch_enabled;
    const ksLock = !isOn && !busy && ks;
    const srv = activeProfileObj();

    const orbCls = busy ? "state-connecting" : isOn ? "state-on" : ksLock ? "state-ks" : "";
    const sizeCls = orbSizePref === "sm" ? "size-sm" : orbSizePref === "lg" ? "size-lg" : "";
    const statusTitle = busy
      ? (localBusyText || state.busy_message || "Выполняем…")
      : isOn ? "Защищено"
      : ksLock ? "Сеть заблокирована"
      : "Отключено";

    const statusSub = busy
      ? "Применяем конфигурацию…"
      : isOn ? `Сессия ${formatDuration(state.vpn_started_at)}`
      : ksLock ? "Kill Switch удерживает трафик"
      : !st.is_admin ? "Требуется настройка системы"
      : "Нажми на сферу для старта";

    const orbIcon = busy ? ICONS.orbShieldConn : isOn ? ICONS.orbShieldOn : ksLock ? ICONS.orbLock : ICONS.orbPower;

    let telemetryHtml = "";
    if (busy) {
      telemetryHtml = `<div class="telemetry-pill connecting"><span class="pulse-dot"></span><span class="truncate">${esc(localBusyText || state.busy_message || "Синхронизация…")}</span></div>`;
    } else if (!st.is_admin) {
      telemetryHtml = `<button type="button" class="telemetry-pill alert" id="btnQuickSetup">Настроить систему →</button>`;
    } else if (!st.singbox_found || (state.platform === "windows" && !st.wintun_found)) {
      telemetryHtml = `<div class="telemetry-pill ks">Не найден встроенный sing-box</div>`;
    } else if (isOn) {
      telemetryHtml = `<div class="telemetry-pill mono"><span style="color:var(--w-green);" id="spdDown">↓ ${formatSpeed(state.download_bps)}</span><span style="opacity:0.24;">|</span><span style="color:var(--w-cyan);" id="spdUp">↑ ${formatSpeed(state.upload_bps)}</span></div>`;
    } else if (ksLock) {
      telemetryHtml = `<div class="telemetry-pill ks">Выход в сеть закрыт · Включи VPN</div>`;
    } else {
      telemetryHtml = `<div class="telemetry-pill off">Готов к подключению · Прямой канал</div>`;
    }

    const ip = state.ip_result;
    const ipClean = ip ? (!ip.is_hosting && !ip.is_proxy) : false;
    const ipChipCls = ip ? (ipClean ? "clean" : "warn") : "direct";
    const ipChipTxt = ip ? (ipClean ? "✓ Чистый IP" : "Дата-центр") : (isOn ? "Проверить" : "Не проверен");
    const ipGeo = ip
      ? ((ip.city ? `${ip.country}, ${ip.city}` : ip.country) + (ip.asn || ip.isp ? ` · ${ip.asn || ip.isp}` : ""))
      : "Нажми ↻, чтобы узнать внешний IP";

    return `
      <div class="home-topbar">
        <button type="button" data-go="settings" data-dir="push" class="icon-ghost-btn" title="Настройки">
          ${ICONS.gear}
          ${state.update_info?.has_update ? `<span class="badge-dot"></span>` : ""}
        </button>

        <button type="button" id="btnServerDropdown" class="server-pill-btn" title="Выбрать сервер">
          <span class="srv-dot" style="background:${isOn ? "var(--w-green)" : "var(--w-subtle)"};"></span>
          <span class="srv-name">${esc(srv.name)}</span>
          <span class="srv-proto">${esc(srv.badge)}</span>
          <span style="opacity:0.55;display:inline-flex;">${ICONS.chevUpDown}</span>
        </button>

        <button type="button" id="btnQuickAddSrv" class="icon-ghost-btn" title="Импорт сервера по ссылке">
          ${ICONS.plus}
        </button>
      </div>

      <div class="home-body">
        <div class="hero-center">
          <div class="orb-wrap ${sizeCls}" id="orbWrap">
            <div class="orb-ring ${orbCls}"></div>
            <div class="orb-ripple" id="orbRipple"></div>
            ${busy ? `<div class="orb-spinner"></div>` : ""}
            <button type="button" class="orb-btn ${orbCls}" id="btnOrb" ${busy ? "disabled" : ""} aria-label="${isOn ? "Выключить VPN" : "Включить VPN"}">
              ${orbIcon}
              <span class="orb-cap">${busy ? "Синхр." : isOn ? "Активен" : "Старт"}</span>
            </button>
          </div>
          <div class="hero-title truncate" id="heroStatusTitle">${esc(statusTitle)}</div>
          <div class="hero-sub mono truncate ${ksLock ? "amber" : ""}" id="heroSubLabel">${esc(statusSub)}</div>
          <div class="telemetry-slot" id="telemetrySlot">${telemetryHtml}</div>
        </div>

        <div class="home-stack">
          <div class="glass-card ip-card">
            <div class="ip-card-top">
              <div class="ip-label-row">
                <span>Внешний IP</span>
                ${infoIcon("cleanIp")}
              </div>
              <div class="ip-badges">
                <span class="status-chip ${ipChipCls}">${ipChipTxt}</span>
                <button type="button" id="btnRefreshIp" class="mini-circle-btn ${state.checking_ip ? "spinning" : ""}" ${state.checking_ip ? "disabled" : ""} title="Проверить IP">${ICONS.refresh}</button>
              </div>
            </div>
            <button type="button" id="btnCopyIp" class="ip-copy-btn" title="${ip ? "Скопировать IP" : "Проверить IP"}">
              <div class="ip-addr mono truncate">${ip ? esc(ip.ip) : "—"}</div>
              <div class="ip-geo">${esc(ipGeo)}</div>
            </button>
          </div>

          <div class="glass-card ks-card ${ksLock ? "amber" : ""}">
            <div class="ks-left">
              <div class="ks-badge ${ksLock ? "amber" : ks ? "active" : ""}">${ICONS.lock}</div>
              <div style="min-width:0;flex:1;">
                <div class="ks-title-row"><span>Kill Switch</span>${infoIcon("killSwitch")}</div>
                <div class="ks-sub ${ksLock ? "amber" : ""}">${ksLock ? "Блокирует сеть без VPN" : `Защита от утечки IP (${esc(state.firewall_name || "Firewall")})`}</div>
              </div>
            </div>
            <button type="button" class="mac-switch ${ks ? "on" : ""} ${ksLock ? "amber" : ""}" id="btnToggleKs" ${busy || !st.is_admin ? "disabled" : ""} aria-label="Kill Switch"></button>
          </div>

          <div class="dns-strip">
            <span class="truncate">${esc(st.active_interface || state.platform_name || "Сеть")} · DNS <span class="mono">${esc(st.direct_dns || "авто")}</span></span>
            <button type="button" id="btnQuickReset" class="dns-reset-btn" ${busy || !st.is_admin ? "disabled" : ""}>Сброс сети</button>
          </div>
        </div>
      </div>`;
  }

  function renderSettingsHtml() {
    const mode = modeMeta(currentMode());
    const srv = activeProfileObj();
    const prefs = state.preferences || { auto_connect: false };
    const upd = state.update_info;
    const busy = localBusy || state.is_busy;

    return `
      ${subNavBar("Настройки", "home")}
      <div class="page-scroll">
        <div class="section-block">
          <div class="section-label">Туннель</div>
          <div class="list-group">
            <div id="setRowMode" class="list-row clickable" role="button" tabindex="0">
              <div class="row-left">
                <span class="row-title">Режим работы</span>
                ${infoIcon("mode")}
              </div>
              <span class="row-right picker">
                <span class="row-val-trunc">${esc(mode.title)}</span>
                ${ICONS.chevUpDown}
              </span>
            </div>

            <div data-go="rules" data-dir="push" class="list-row clickable" role="button" tabindex="0">
              <div class="row-left"><span class="row-title">Правила и исключения</span></div>
              <span class="row-right">${ICONS.chevRight}</span>
            </div>

            <div data-go="traffic" data-dir="push" class="list-row clickable" role="button" tabindex="0">
              <div class="row-left"><span class="row-title">Живой трафик</span></div>
              <span class="row-right">${ICONS.chevRight}</span>
            </div>

            <div data-go="servers" data-dir="push" data-from="settings" class="list-row clickable" role="button" tabindex="0">
              <div class="row-left"><span class="row-title">Серверы</span></div>
              <span class="row-right"><span class="row-val-trunc">${esc(srv.name)}</span>${ICONS.chevRight}</span>
            </div>
          </div>
        </div>

        <div class="section-block">
          <div class="section-label">Интерфейс</div>
          <div class="list-group">
            <div id="setRowTheme" class="list-row clickable" role="button" tabindex="0">
              <div class="row-left"><span class="row-title">Тема оформления</span></div>
              <span class="row-right picker"><span>${esc(themeLabel(themePref))}</span>${ICONS.chevUpDown}</span>
            </div>

            <div id="setRowOrbSize" class="list-row clickable" role="button" tabindex="0">
              <div class="row-left"><span class="row-title">Размер кнопки</span></div>
              <span class="row-right picker"><span>${esc(orbSizeLabel(orbSizePref))}</span>${ICONS.chevUpDown}</span>
            </div>

            <div class="list-row">
              <div class="row-left">
                <span class="row-title">Автоподключение</span>
                ${infoIcon("autoconnect")}
              </div>
              <button type="button" class="mac-switch ${prefs.auto_connect ? "on" : ""}" id="setToggleAuto" aria-label="Автоподключение"></button>
            </div>
          </div>
        </div>

        <div class="section-block">
          <div class="section-label">Система и помощь</div>
          <div class="list-group">
            <div id="setRowUpdate" class="list-row clickable" role="button" tabindex="0">
              <div class="row-left">
                <span class="row-title">Обновление</span>
                ${upd?.has_update ? `<span class="pill-tag">v${esc(upd.latest_version)}</span>` : ""}
              </div>
              <span class="row-right"><span class="mono">v${esc(state.version || "1.0.0")}</span>${ICONS.chevRight}</span>
            </div>

            <div id="setRowDiag" class="list-row clickable" role="button" tabindex="0">
              <div class="row-left"><span class="row-title">Проверка серверов</span></div>
              <span class="row-right">${ICONS.chevRight}</span>
            </div>

            <div id="setRowLogs" class="list-row clickable" role="button" tabindex="0">
              <div class="row-left"><span class="row-title">Журнал событий</span></div>
              <span class="row-right">${ICONS.chevRight}</span>
            </div>

            <div id="setRowOnboarding" class="list-row clickable" role="button" tabindex="0">
              <div class="row-left"><span class="row-title">Повторить автонастройку</span></div>
              <span class="row-right">${ICONS.chevRight}</span>
            </div>

            <div data-go="faq" data-dir="push" class="list-row clickable" role="button" tabindex="0">
              <div class="row-left"><span class="row-title">Частые вопросы (FAQ)</span></div>
              <span class="row-right">${ICONS.chevRight}</span>
            </div>
          </div>
        </div>

        <button type="button" id="btnSettingsReset" class="danger-btn" ${busy || !state.status.is_admin ? "disabled" : ""}>Восстановить сеть (аварийный сброс)</button>
      </div>`;
  }

  /* ==================== RULES SCREEN ==================== */
  function renderRulesContentHtml() {
    const r = ensureRulesDraft();
    const isSel = r.routing_mode !== "global";

    if (rulesSubTab === "domains") {
      const q = rulesSearch.trim().toLowerCase();
      const cidrs = (isSel ? r.vpn_ip_cidrs : r.global_bypass.bypass_ip_cidrs).filter((x) => !q || x.toLowerCase().includes(q));
      const suffixes = (isSel ? r.vpn_domain_suffixes : r.global_bypass.bypass_domain_suffixes).filter((x) => !q || x.toLowerCase().includes(q));
      const exacts = (isSel ? r.vpn_domains : r.global_bypass.bypass_domains).filter((x) => !q || x.toLowerCase().includes(q));
      const keywords = isSel ? r.vpn_domain_keywords : r.global_bypass.bypass_domain_keywords;

      const destText = isSel ? "Исключение · через VPN" : "Исключение · напрямую";
      const destColor = isSel ? "var(--w-green)" : "var(--w-muted)";

      let lists = "";
      if (cidrs.length) {
        lists += `
          <div class="section-block">
            <div class="section-label">IP и подсети (${cidrs.length})</div>
            <div class="list-group">${cidrs.map((c) => `
              <div class="list-row">
                <div class="row-stack">
                  <div class="row-title mono" style="font-size:12.5px;font-weight:600;">${esc(c)}</div>
                  <div class="row-sub" style="color:${destColor};">${destText}</div>
                </div>
                <button type="button" data-del-cidr="${esc(c)}" class="del-btn" title="Удалить">${ICONS.close}</button>
              </div>`).join("")}
            </div>
          </div>`;
      }

      lists += `
        <div class="section-block">
          <div class="section-label">Домены и поддомены (${suffixes.length})</div>
          <div class="list-group">
            ${suffixes.length ? suffixes.map((d) => `
              <div class="list-row">
                <div class="row-stack">
                  <div class="row-title mono" style="font-size:12.5px;font-weight:600;">${esc(d)}</div>
                  <div class="row-sub" style="color:${destColor};">${destText}</div>
                </div>
                <button type="button" data-del-suffix="${esc(d)}" class="del-btn" title="Удалить">${ICONS.close}</button>
              </div>`).join("") : `<div class="empty-box">${q ? "Ничего не найдено" : "Список пуст — добавь домен или IP выше"}</div>`}
          </div>
        </div>`;

      if (exacts.length) {
        lists += `
          <div class="section-block">
            <div class="section-label">Точный домен (${exacts.length})</div>
            <div class="list-group">${exacts.map((d) => `
              <div class="list-row">
                <span class="row-title mono" style="font-size:12.5px;font-weight:600;">${esc(d)}</span>
                <button type="button" data-del-exact="${esc(d)}" class="del-btn" title="Удалить">${ICONS.close}</button>
              </div>`).join("")}
            </div>
          </div>`;
      }

      lists += `
        <div class="section-block">
          <div class="section-label">По слову в адресе</div>
          <div class="input-row" style="margin-bottom:${keywords.length ? "8px" : "0"};">
            <input type="text" id="newKeyword" class="glass-input" placeholder="Слово в домене…" />
            <button type="button" id="btnAddKeyword" class="add-sq-btn" title="Добавить">${ICONS.plusSm}</button>
          </div>
          ${keywords.length ? `<div class="list-group">${keywords.map((kw) => `
            <div class="list-row">
              <span class="row-title mono" style="font-size:12.5px;font-weight:600;">*${esc(kw)}*</span>
              <button type="button" data-del-kw="${esc(kw)}" class="del-btn" title="Удалить">${ICONS.close}</button>
            </div>`).join("")}</div>` : ""}
        </div>`;

      return `
        <div class="tab-pane-anim">
          <div class="input-row">
            <input id="inpNewDomain" type="text" placeholder="Домен, URL или IP (example.com)" class="glass-input" />
            <button type="button" id="btnAddDomain" class="add-sq-btn" title="Добавить">${ICONS.plusSm}</button>
          </div>
          <input id="rulesSearchInput" type="text" value="${esc(rulesSearch)}" placeholder="Поиск по сайтам и IP…" class="glass-input" style="flex:none;" />
          <div id="rulesDomainLists" style="display:flex;flex-direction:column;gap:14px;">${lists}</div>
        </div>`;
    }

    if (rulesSubTab === "apps") {
      const procs = isSel ? r.vpn_process_names : r.global_bypass.bypass_process_names;
      const plat = state.platform || "darwin";
      const pickLabel = plat === "windows" ? "+ Выбрать программу (.exe)" : plat === "darwin" ? "+ Выбрать программу (.app)" : "+ Выбрать программу";
      const ph = plat === "windows" ? "Или имя процесса (Cursor.exe)" : "Или имя процесса (Telegram)";
      return `
        <div class="tab-pane-anim">
          <button type="button" id="btnPickExe" class="primary-btn">${pickLabel}</button>
          <div class="input-row">
            <input id="newAppName" type="text" placeholder="${ph}" class="glass-input" />
            <button type="button" id="btnAddApp" class="add-sq-btn" title="Добавить">${ICONS.plusSm}</button>
          </div>
          <div class="list-group">
            ${procs.length ? procs.map((p) => `
              <div class="list-row">
                <div class="row-left">
                  <span class="app-avatar">${esc((p[0] || "A").toUpperCase())}</span>
                  <div class="row-stack">
                    <div class="row-title mono" style="font-size:12.5px;font-weight:600;">${esc(p)}</div>
                    <div class="row-sub">${isSel ? "Исключение · через VPN" : "Исключение · напрямую"}</div>
                  </div>
                </div>
                <button type="button" data-del-app="${esc(p)}" class="del-btn" title="Удалить">${ICONS.close}</button>
              </div>`).join("") : `<div class="empty-box">Программы не добавлены</div>`}
          </div>
        </div>`;
    }

    if (rulesSubTab === "direct" && isSel) {
      const dCidrs = r.direct_ip_cidrs || [];
      const dDoms = r.direct_domain_suffixes || [];
      return `
        <div class="tab-pane-anim">
          <div style="display:flex;align-items:center;justify-content:space-between;padding:0 4px;">
            <span style="font-size:11.5px;color:var(--w-muted);">Всегда идут напрямую (поверх списков)</span>
            ${infoIcon("forceDirect")}
          </div>
          <div class="input-row">
            <input id="inpNewDirect" type="text" placeholder="Домен или IP (example.com)" class="glass-input" />
            <button type="button" id="btnAddDirect" class="add-sq-btn">${ICONS.plusSm}</button>
          </div>
          ${(!dCidrs.length && !dDoms.length)
            ? `<div class="list-group"><div class="empty-box">Список пуст — всё вне списков VPN уже идёт напрямую</div></div>`
            : `
              ${dCidrs.length ? `<div class="section-block"><div class="section-label">IP и подсети напрямую</div><div class="list-group">${dCidrs.map((c) => `
                <div class="list-row">
                  <span class="row-title mono" style="font-size:12.5px;font-weight:600;">${esc(c)}</span>
                  <button type="button" data-del-dcidr="${esc(c)}" class="del-btn">${ICONS.close}</button>
                </div>`).join("")}</div></div>` : ""}
              ${dDoms.length ? `<div class="section-block"><div class="section-label">Сайты напрямую</div><div class="list-group">${dDoms.map((d) => `
                <div class="list-row">
                  <div class="row-stack">
                    <div class="row-title mono" style="font-size:12.5px;font-weight:600;">${esc(d)}</div>
                    <div class="row-sub">Всегда напрямую</div>
                  </div>
                  <button type="button" data-del-ddom="${esc(d)}" class="del-btn">${ICONS.close}</button>
                </div>`).join("")}</div></div>` : ""}`}
        </div>`;
    }

    // Rule-sets ("Списки")
    const enabledSet = new Set(isSel ? r.enabled_rule_sets : r.global_bypass.bypass_rule_sets);
    let catsHtml = "";
    for (const cat of state.rule_set_categories || []) {
      const items = (state.rule_set_catalog || []).filter((x) => x.category === cat);
      if (!items.length) continue;
      catsHtml += `
        <div class="section-block">
          <div class="section-label">${esc(cat)}</div>
          <div class="list-group">
            ${items.map((item) => {
              const on = enabledSet.has(item.id);
              return `
                <div class="list-row">
                  <div class="row-stack">
                    <div class="row-title" style="font-weight:600;">${esc(item.title)}</div>
                    <div class="row-sub">${esc(item.description)}</div>
                  </div>
                  <button type="button" class="mac-switch ${on ? "on" : ""} ${!isSel && on ? "blue" : ""}" data-toggle-rs="${esc(item.id)}"></button>
                </div>`;
            }).join("")}
          </div>
        </div>`;
    }

    return `
      <div class="tab-pane-anim">
        <div style="display:flex;align-items:center;justify-content:space-between;padding:0 4px;">
          <div style="display:flex;align-items:center;gap:6px;">
            <span style="font-size:11.5px;color:var(--w-muted);">${isSel ? "Готовые списки через VPN" : "Готовые списки напрямую"}</span>
            ${infoIcon("lists")}
          </div>
          <button type="button" id="btnUpdateRuleSets" class="mode-banner-btn" ${state.updating_rule_sets ? "disabled" : ""}>
            ${state.updating_rule_sets ? `<span class="spinner" style="width:11px;height:11px;"></span><span>Обновляем…</span>` : `${ICONS.refresh}<span>Обновить</span>`}
          </button>
        </div>
        ${catsHtml}
      </div>`;
  }

  function renderRulesHtml() {
    const r = ensureRulesDraft();
    const isSel = r.routing_mode !== "global";
    const mode = modeMeta(r.routing_mode);
    const subTabs = isSel
      ? [{ id: "domains", label: "Сайты" }, { id: "apps", label: "Программы" }, { id: "lists", label: "Списки" }, { id: "direct", label: "Напрямую" }]
      : [{ id: "domains", label: "Сайты" }, { id: "apps", label: "Программы" }, { id: "lists", label: "Списки" }];
    if (!subTabs.some((t) => t.id === rulesSubTab)) rulesSubTab = "domains";
    const subIdx = subTabs.findIndex((t) => t.id === rulesSubTab);

    return `
      ${subNavBar("Правила", "settings")}
      <div class="page-scroll ${rulesDirty ? "has-dirty" : ""}" style="gap:14px;">
        <div class="glass-card mode-banner ${isSel ? "cyan" : "blue"}">
          <div class="row-stack">
            <div class="row-title" style="font-weight:700;">${mode.title}</div>
            <div class="row-sub">${mode.shortDesc}</div>
          </div>
          <button type="button" id="btnRulesModeDrop" class="mode-banner-btn"><span>Сменить</span>${ICONS.chevUpDown}</button>
        </div>

        <div class="seg-track" id="rulesSeg" style="grid-template-columns:repeat(${subTabs.length}, 1fr);">
          <div class="seg-pill-bg" id="rulesSegBg" style="width:calc((100% - 6px) / ${subTabs.length});transform:translateX(${subIdx * 100}%);"></div>
          ${subTabs.map((t, i) => `<button type="button" class="seg-item ${rulesSubTab === t.id ? "active" : ""}" data-rsub="${t.id}" data-ridx="${i}">${t.label}</button>`).join("")}
        </div>

        <div id="rulesTabPane">${renderRulesContentHtml()}</div>
      </div>`;
  }

  /* ==================== LIVE TRAFFIC SCREEN ==================== */
  function isConnVpn(c) {
    const chains = c.chains || [];
    return !chains.includes("direct") && !chains.includes("block");
  }

  function connTarget(c) {
    const m = c.metadata || {};
    return m.host || m.destinationIP || "";
  }

  function connProcess(c) {
    const p = c.metadata?.processPath || "";
    if (!p) return "Система";
    const parts = p.split(/[\\/]/);
    return parts[parts.length - 1] || p;
  }

  function renderTrafficListHtml() {
    if (!state.status.clash_api_up) {
      return `<div class="list-group"><div class="empty-box">Включи VPN, чтобы видеть активные соединения и управлять маршрутами в 1 клик.</div></div>`;
    }
    const isSel = currentMode() === "selective";
    const q = connSearch.trim().toLowerCase();
    const list = connections.filter((c) => {
      const vpn = isConnVpn(c);
      if (connFilter === "vpn" && !vpn) return false;
      if (connFilter === "direct" && vpn) return false;
      if (q) {
        const hay = `${connTarget(c)} ${connProcess(c)} ${c.rule || ""} ${c.rulePayload || ""}`.toLowerCase();
        if (!hay.includes(q)) return false;
      }
      return true;
    }).slice(0, 80);

    if (!list.length) {
      return `<div class="list-group"><div class="empty-box">${q ? "Совпадений не найдено" : "Активных соединений пока нет"}</div></div>`;
    }

    const busy = localBusy || state.is_busy;
    return `
      <div class="list-group">
        ${list.map((c) => {
          const isVpn = isConnVpn(c);
          const host = connTarget(c) || "—";
          const proc = connProcess(c);
          const ruleLabel = c.rulePayload ? `${c.rule}:${c.rulePayload}` : (c.rule || (isVpn ? "VPN" : "Напрямую"));
          let btnHtml = "";
          if (host !== "—") {
            if (isSel) {
              btnHtml = isVpn
                ? `<button type="button" data-route-target="${esc(host)}" data-route-action="to_direct" class="route-chip vpn" ${busy ? "disabled" : ""}>В VPN</button>`
                : `<button type="button" data-route-target="${esc(host)}" data-route-action="to_vpn" class="route-chip add" ${busy ? "disabled" : ""}>+ В VPN</button>`;
            } else {
              btnHtml = isVpn
                ? `<button type="button" data-route-target="${esc(host)}" data-route-action="to_direct" class="route-chip neutral" ${busy ? "disabled" : ""}>В исключения</button>`
                : `<button type="button" data-route-target="${esc(host)}" data-route-action="to_vpn" class="route-chip muted" ${busy ? "disabled" : ""}>Исключение</button>`;
            }
          }
          return `
            <div class="list-row">
              <div class="row-left">
                <span style="width:7px;height:7px;border-radius:50%;flex-shrink:0;background:${isVpn ? "var(--w-green)" : "var(--w-subtle)"};"></span>
                <div class="row-stack">
                  <div class="row-title mono" style="font-size:12.5px;font-weight:600;">${esc(host)}</div>
                  <div class="row-sub">${esc(proc)} · ${esc(ruleLabel)} · ↓ ${formatBytes(c.download)}</div>
                </div>
              </div>
              ${btnHtml}
            </div>`;
        }).join("")}
      </div>`;
  }

  function renderTrafficHtml() {
    const vpnCnt = connections.filter(isConnVpn).length;
    const directCnt = connections.length - vpnCnt;
    const fIdx = { all: 0, vpn: 1, direct: 2 }[connFilter] ?? 0;
    const pauseBtn = `<button type="button" id="btnPauseConn" class="nav-action-btn" title="${connPaused ? "Продолжить" : "Пауза"}">${connPaused ? ICONS.play : ICONS.pause}</button>`;

    return `
      ${subNavBar("Живой трафик", "settings", pauseBtn)}
      <div class="page-scroll" style="gap:12px;">
        <div class="seg-track" style="grid-template-columns:repeat(3, 1fr);">
          <div class="seg-pill-bg" id="connSegBg" style="width:calc((100% - 6px) / 3);transform:translateX(${fIdx * 100}%);"></div>
          <button type="button" class="seg-item ${connFilter === "all" ? "active" : ""}" data-cf="all" data-cidx="0" id="tabConnAll">Все (${connections.length})</button>
          <button type="button" class="seg-item ${connFilter === "vpn" ? "active" : ""}" data-cf="vpn" data-cidx="1" id="tabConnVpn">VPN (${vpnCnt})</button>
          <button type="button" class="seg-item ${connFilter === "direct" ? "active" : ""}" data-cf="direct" data-cidx="2" id="tabConnDirect">Напрямую (${directCnt})</button>
        </div>
        <input id="inpConnSearch" type="text" value="${esc(connSearch)}" placeholder="Поиск домена или программы…" class="glass-input" style="flex:none;" />
        <div id="trafficListPane">${renderTrafficListHtml()}</div>
      </div>`;
  }

  /* ==================== SERVERS SCREEN ==================== */
  function renderServersHtml() {
    const pf = state.profiles_file || { default_profile_id: "", profiles: [] };
    const profiles = pf.profiles || [];
    const vpnOn = state.status.vpn_running;
    const activeTag = vpnOn ? (state.active_outbound_tag || pf.default_profile_id) : pf.default_profile_id;

    const rightActions = `
      <button type="button" id="btnPingAll" class="nav-action-btn" title="Замерить пинг" ${pingingProxies ? "disabled" : ""} style="color:var(--w-accent-text);">${pingingProxies ? `<span class="spinner" style="width:12px;height:12px;"></span>` : ICONS.bolt}</button>
      <button type="button" id="btnOpenImport" class="nav-action-btn" title="Импорт по ссылке">${ICONS.link}</button>
      <button type="button" id="btnOpenNewSrv" class="nav-action-btn" title="Новый сервер">${ICONS.plusSm}</button>`;

    const autoCard = state.status.clash_api_up && profiles.filter((p) => p.enabled).length > 1 ? `
      <div data-pick-srv="proxy-auto" class="glass-card srv-card clickable ${activeTag === "proxy-auto" ? "selected" : ""}" role="button" tabindex="0">
        <div class="row-stack">
          <div style="display:flex;align-items:center;gap:6px;">
            <span class="row-title" style="font-weight:600;">Автовыбор (по пингу)</span>
            <span class="srv-badge-mini" style="background:var(--w-cyan-soft);color:var(--w-cyan);">AUTO</span>
          </div>
          <div class="row-sub">Автоматически выбирает быстрый сервер</div>
        </div>
        <span class="srv-check">${ICONS.check}</span>
      </div>` : "";

    return `
      ${subNavBar("Серверы", backFromServers, rightActions)}
      <div class="page-scroll" style="gap:10px;">
        ${autoCard}
        ${profiles.length ? profiles.map((p) => {
          const proto = PROTOCOLS[p.protocol] || PROTOCOLS.hysteria2;
          const isSel = activeTag === p.id;
          const isDef = pf.default_profile_id === p.id;
          const ep = p.server_ports ? `${p.server}:[${p.server_ports}]` : `${p.server}:${p.server_port || 443}`;
          const delay = state.proxy_delays?.[p.id];
          return `
            <div class="glass-card srv-card ${p.enabled ? "clickable" : "disabled-srv"} ${isSel ? "selected" : ""}" ${p.enabled ? `data-pick-srv="${esc(p.id)}" role="button" tabindex="0"` : ""}>
              <div class="row-stack">
                <div style="display:flex;align-items:center;gap:6px;">
                  <span class="row-title" style="font-weight:600;">${esc(p.name)}</span>
                  <span class="srv-badge-mini">${esc(proto.badge)}</span>
                  ${isDef ? `<span style="font-size:10.5px;color:var(--w-orange);">★</span>` : ""}
                </div>
                <div class="row-sub mono" style="font-size:11px;">${esc(ep)}${delay > 0 ? ` · ${delay} ms` : ""}</div>
              </div>
              <div style="display:flex;align-items:center;gap:6px;flex-shrink:0;">
                <button type="button" class="edit-btn" data-srv-edit="${esc(p.id)}" title="Изменить">${ICONS.edit}</button>
                <button type="button" class="del-btn" data-srv-del="${esc(p.id)}" title="Удалить">${ICONS.close}</button>
                <button type="button" class="mac-switch ${p.enabled ? "on" : ""}" style="transform:scale(0.84);" data-srv-toggle="${esc(p.id)}" title="Включить / выключить"></button>
              </div>
            </div>`;
        }).join("") : `<div class="list-group"><div class="empty-box">Серверов пока нет. Нажми «🔗» (ссылка) или «+» сверху, чтобы добавить первый сервер.</div></div>`}
      </div>`;
  }

  /* ==================== FAQ SCREEN (9 TOPICS, SMOOTH ACCORDIONS) ==================== */
  function renderFaqHtml() {
    const plat = state.platform || "darwin";
    const emergencyCli = plat === "windows"
      ? "Через терминал Windows: SkrepaTunnel.exe --emergency-off"
      : plat === "darwin"
      ? "Через терминал macOS: sudo /usr/local/libexec/skrepa-ctl emergency-off"
      : "Через терминал Linux: sudo /usr/libexec/skrepatunnel/skrepa-ctl emergency-off";

    const faqs = [
      {
        q: "Чем отличаются два режима работы?",
        a: "• Исключения через VPN — весь трафик идёт напрямую, а указанные сайты, программы и готовые списки идут через VPN.\n• Исключения без VPN — весь трафик идёт через VPN, а исключения идут напрямую.\n\nУ каждого режима хранится свой отдельный набор исключений.",
      },
      {
        q: "Нужно ли перезапускать VPN после изменения правил?",
        a: "• Нет. После нажатия «Применить», смены режима или 1-клик действия в «Живом трафике» приложение автоматически обновляет конфигурацию активного туннеля.",
      },
      {
        q: "Как быстро добавить сайт в исключения?",
        a: "• Открой Настройки → Живой трафик, найди нужный домен и нажми кнопку напротив него.\n• Изменение применяется сразу, а в уведомлении появляется кнопка «Отменить».",
      },
      {
        q: "Как добавить целую программу в исключения?",
        a: "• Открой Настройки → Правила и исключения → Программы и выбери приложение через системный диалог.\n• Все соединения этой программы автоматически пойдут по правилу текущего режима.",
      },
      {
        q: "Как работает Kill Switch и почему иногда нет интернета?",
        a: "• Kill Switch на уровне системного файрвола (" + (state.firewall_name || "Firewall") + ") блокирует любой прямой выход в сеть, пока VPN выключен или переподключается.\n• Чтобы выйти в интернет без VPN, выключи тумблер Kill Switch на главном экране.",
      },
      {
        q: "Что означает статус «Чистый IP»?",
        a: "• Сайты определяют выходной IP-адрес как обычный домашний интернет, а не дата-центр.\n• Благодаря этому реже появляются капчи и ограничения доступа.",
      },
      {
        q: "Как выбрать самый быстрый сервер?",
        a: "• Кликни по капсуле сервера сверху на главном экране для быстрого переключения, либо открой Настройки → Серверы.\n• Нажми ⚡ сверху, чтобы замерить реальную задержку всех включённых серверов.",
      },
      {
        q: "Как работают готовые списки и как их обновлять?",
        a: "• В Настройки → Правила и исключения → Списки доступно 21 локальная база доменов и IP.\n• Они включаются тумблером и обновляются кнопкой «Обновить».",
      },
      {
        q: "Пропал интернет — как восстановить сеть?",
        a: "• Нажми «Сброс сети» внизу главного экрана (или «Восстановить сеть» внизу Настроек).\n• Это выключит VPN, полностью снимет правила Kill Switch и очистит кэш DNS.\n\n" + emergencyCli,
      },
    ];

    return `
      ${subNavBar("Частые вопросы", "settings")}
      <div class="page-scroll">
        <div class="list-group">
          ${faqs.map((f, idx) => `
            <div class="faq-item ${openFaq === idx ? "open" : ""}" data-faq-item="${idx}">
              <button type="button" class="faq-trigger" data-faq="${idx}">
                <span>${esc(f.q)}</span>
                <span class="faq-chev">${ICONS.chevRight}</span>
              </button>
              <div class="faq-collapse">
                <div class="faq-inner"><div class="faq-body">${esc(f.a)}</div></div>
              </div>
            </div>`).join("")}
        </div>
      </div>`;
  }

  function pageHtmlFor(screen) {
    if (screen === "home") return renderHomeHtml();
    if (screen === "settings") return renderSettingsHtml();
    if (screen === "rules") return renderRulesHtml();
    if (screen === "traffic") return renderTrafficHtml();
    if (screen === "servers") return renderServersHtml();
    if (screen === "faq") return renderFaqHtml();
    return renderHomeHtml();
  }

  /* ==================== DROPDOWN BUILDERS ==================== */
  function openModeDropdown(anchorEl) {
    const cur = currentMode();
    openDropdown(anchorEl, [
      {
        label: "Исключения через VPN",
        sub: "Напрямую · исключения → VPN",
        selected: cur === "selective",
        onSelect: () => { if (cur !== "selective") selectRoutingMode("selective"); },
      },
      {
        label: "Исключения без VPN",
        sub: "Через VPN · исключения → Напрямую",
        selected: cur === "global",
        onSelect: () => { if (cur !== "global") selectRoutingMode("global"); },
      },
    ], "right");
  }

  function openThemeDropdown(anchorEl) {
    const opts = [
      { id: "dark", label: "Тёмная" },
      { id: "light", label: "Светлая" },
      { id: "auto", label: "Системная" },
    ];
    openDropdown(anchorEl, opts.map((o) => ({
      label: o.label,
      selected: themePref === o.id,
      onSelect: () => {
        themePref = o.id;
        localStorage.setItem("skrepa_theme", themePref);
        applyTheme();
        renderInPlace();
      },
    })), "right");
  }

  function openOrbSizeDropdown(anchorEl) {
    const opts = [
      { id: "sm", label: "Компактный" },
      { id: "normal", label: "Нормальный" },
      { id: "lg", label: "Крупный" },
    ];
    openDropdown(anchorEl, opts.map((o) => ({
      label: o.label,
      selected: orbSizePref === o.id,
      onSelect: () => {
        orbSizePref = o.id;
        localStorage.setItem("skrepa_orb_size", orbSizePref);
        renderInPlace();
        showToast(`Размер кнопки: ${o.label}`);
      },
    })), "right");
  }

  function openServerDropdown(anchorEl) {
    const pf = state.profiles_file || { default_profile_id: "", profiles: [] };
    const enabledProfiles = (pf.profiles || []).filter((p) => p.enabled);
    const activeTag = state.status.vpn_running ? (state.active_outbound_tag || pf.default_profile_id) : pf.default_profile_id;

    const items = [];
    if (state.status.clash_api_up && enabledProfiles.length > 1) {
      items.push({
        label: "Автовыбор (по пингу)",
        sub: "AUTO · Лучший доступный",
        selected: activeTag === "proxy-auto",
        onSelect: () => pickServerTag("proxy-auto"),
      });
    }
    for (const p of enabledProfiles) {
      const proto = PROTOCOLS[p.protocol] || PROTOCOLS.hysteria2;
      const delay = state.proxy_delays?.[p.id];
      items.push({
        label: p.name || p.id,
        sub: `${proto.badge}${delay > 0 ? " · " + delay + " ms" : ""}`,
        selected: activeTag === p.id,
        onSelect: () => pickServerTag(p.id),
      });
    }
    if (items.length) items.push({ sep: true });
    items.push({
      label: enabledProfiles.length ? "Все серверы и пинг…" : "Добавить первый сервер…",
      selected: false,
      onSelect: () => {
        backFromServers = "home";
        navigateTo("servers", "push");
      },
    });
    openDropdown(anchorEl, items, "center");
  }

  /* ==================== ANIMATED NAVIGATION ENGINE ==================== */
  const navStage = document.getElementById("navStage");

  function createPageNode(screen) {
    const el = document.createElement("div");
    el.className = "nav-page" + (screen !== "home" ? " is-subpage" : "");
    el.dataset.screen = screen;
    el.innerHTML = pageHtmlFor(screen);
    bindPageEvents(el, screen);
    return el;
  }

  function navigateTo(nextScreen, forcedDir = null) {
    closeDropdown();
    hideInfoPopover();
    closeSheet();

    const prevScreen = activeScreen;
    if (nextScreen === prevScreen && currentPageEl) {
      renderInPlace();
      return;
    }

    const dir = forcedDir || ((SCREEN_DEPTH[nextScreen] ?? 1) >= (SCREEN_DEPTH[prevScreen] ?? 0) ? "push" : "pop");
    activeScreen = nextScreen;
    updateShellChrome();

    const incoming = createPageNode(nextScreen);
    const outgoing = currentPageEl;

    if (!outgoing) {
      incoming.classList.add("at-center");
      navStage.innerHTML = "";
      navStage.appendChild(incoming);
      currentPageEl = incoming;
      if (nextScreen === "traffic") pollConnections();
      return;
    }

    incoming.classList.add(dir === "push" ? "enter-from-right" : "enter-from-left");
    navStage.appendChild(incoming);
    void incoming.offsetWidth;

    incoming.classList.remove("enter-from-right", "enter-from-left");
    incoming.classList.add("at-center");

    outgoing.classList.remove("at-center");
    outgoing.classList.add(dir === "push" ? "exit-to-left" : "exit-to-right");

    currentPageEl = incoming;
    setTimeout(() => { if (outgoing.parentNode === navStage) outgoing.remove(); }, 360);

    if (nextScreen === "traffic") pollConnections();
  }

  function renderInPlace() {
    if (!state) return;
    closeDropdown();
    hideInfoPopover();
    updateShellChrome();
    renderOnboarding();
    if (onboardingActive) return;

    const prevScroll = currentPageEl?.querySelector(".page-scroll")?.scrollTop || 0;
    const next = createPageNode(activeScreen);
    next.classList.add("at-center");
    navStage.innerHTML = "";
    navStage.appendChild(next);
    currentPageEl = next;
    const sc = currentPageEl.querySelector(".page-scroll");
    if (sc && prevScroll > 0) sc.scrollTop = prevScroll;
    if (activeSheet) renderSheet();
  }

  /* ==================== ACTIONS ==================== */
  async function selectRoutingMode(mode) {
    localBusy = true;
    localBusyText = "Переключаем режим…";
    renderInPlace();
    try {
      const res = await api("/api/mode/select", "POST", { mode });
      rulesDirty = false;
      rulesDraft = cloneRules(state.rules);
      showToast(res.message || `Режим: ${modeMeta(mode).title}`);
    } catch (e) {
      showToast(e.message, "err");
    } finally {
      localBusy = false;
      localBusyText = "";
      renderInPlace();
    }
  }

  async function pickServerTag(tag) {
    if (state.status.clash_api_up) {
      try {
        const res = await api("/api/outbound/select", "POST", { tag });
        showToast(res.message);
        renderInPlace();
      } catch (e) {
        showToast(e.message, "err");
      }
    } else if (tag !== "proxy-auto") {
      const next = structuredClone(state.profiles_file);
      next.default_profile_id = tag;
      await saveProfiles(next, true);
    }
  }

  async function saveProfiles(nextPf, resetCache) {
    localBusy = true;
    localBusyText = "Применяем серверы…";
    renderInPlace();
    try {
      const res = await api("/api/profiles/save", "POST", { profiles_file: nextPf, reset_cache: !!resetCache });
      showToast(res.message || "Серверы сохранены");
    } catch (e) {
      showToast(e.message, "err");
    } finally {
      localBusy = false;
      localBusyText = "";
      renderInPlace();
    }
  }

  async function saveRulesDraft() {
    if (!rulesDraft) return;
    localBusy = true;
    localBusyText = "Применяем правила…";
    renderInPlace();
    try {
      const res = await api("/api/rules/save", "POST", rulesDraft);
      rulesDirty = false;
      rulesDraft = cloneRules(state.rules);
      showToast(res.message || "Правила применены");
    } catch (e) {
      showToast(e.message, "err");
    } finally {
      localBusy = false;
      localBusyText = "";
      renderInPlace();
    }
  }

  async function triggerQuickSetup() {
    setupRunning = true;
    localBusy = true;
    localBusyText = "Настраиваем систему…";
    renderInPlace();
    try {
      const res = await api("/api/elevate", "POST");
      showToast(res.message || "Система настроена");
    } catch (e) {
      showToast(e.message, "err");
    } finally {
      setupRunning = false;
      localBusy = false;
      localBusyText = "";
      renderInPlace();
    }
  }

  /* ==================== PAGE EVENT BINDINGS ==================== */
  function bindPageEvents(root, screen) {
    root.querySelectorAll("[data-go]").forEach((el) => {
      el.addEventListener("click", (e) => {
        if (e.target.closest(".info-btn")) return;
        if (el.dataset.from) backFromServers = el.dataset.from;
        navigateTo(el.dataset.go, el.dataset.dir || null);
      });
    });

    if (screen === "home") {
      root.querySelector("#btnServerDropdown")?.addEventListener("click", (e) => openServerDropdown(e.currentTarget));
      root.querySelector("#btnQuickAddSrv")?.addEventListener("click", () => { activeSheet = "import"; renderSheet(); });
      root.querySelector("#btnQuickSetup")?.addEventListener("click", triggerQuickSetup);

      root.querySelector("#btnOrb")?.addEventListener("click", async () => {
        if (localBusy || state.is_busy) return;
        if (!state.status.is_admin) {
          await triggerQuickSetup();
          return;
        }
        const wasRunning = state.status.vpn_running;
        if (!wasRunning && !(state.profiles_file?.profiles || []).some((p) => p.enabled)) {
          showToast("Сначала добавь сервер", "warn");
          activeSheet = "import";
          renderSheet();
          return;
        }
        localBusy = true;
        localBusyText = wasRunning ? "Останавливаем VPN…" : "Подключаемся…";
        renderInPlace();
        try {
          const res = await api("/api/vpn/toggle", "POST");
          const tone = !state.status.vpn_running && state.status.killswitch_enabled ? "warn" : "ok";
          showToast(res.message, tone);
        } catch (e) {
          showToast(e.message, "err");
        } finally {
          localBusy = false;
          localBusyText = "";
          renderInPlace();
          if (!wasRunning && state.status.vpn_running) {
            const rip = currentPageEl?.querySelector("#orbRipple");
            if (rip) { rip.classList.remove("fire"); void rip.offsetWidth; rip.classList.add("fire"); }
          }
        }
      });

      root.querySelector("#btnRefreshIp")?.addEventListener("click", async () => {
        if (state.checking_ip) return;
        state.checking_ip = true;
        renderInPlace();
        try {
          const res = await api("/api/ip/check", "POST");
          if (res.message) showToast(res.message, "warn");
          else showToast("Внешний IP обновлён");
        } catch (e) {
          showToast(e.message, "err");
        } finally {
          renderInPlace();
        }
      });

      root.querySelector("#btnCopyIp")?.addEventListener("click", async () => {
        const ip = state.ip_result?.ip;
        if (!ip) {
          root.querySelector("#btnRefreshIp")?.click();
          return;
        }
        try {
          await navigator.clipboard.writeText(ip);
          showToast(`Скопировано: ${ip}`);
        } catch {
          showToast(ip);
        }
      });

      root.querySelector("#btnToggleKs")?.addEventListener("click", async (e) => {
        if (localBusy || state.is_busy || !state.status.is_admin) return;
        const enable = !state.status.killswitch_enabled;
        e.currentTarget.classList.toggle("on", enable);
        localBusy = true;
        localBusyText = enable ? "Включаем Kill Switch…" : "Отключаем Kill Switch…";
        try {
          const res = await api("/api/killswitch", "POST", { enable });
          showToast(res.message, enable && !state.status.vpn_running ? "warn" : "ok");
        } catch (err) {
          showToast(err.message, "err");
        } finally {
          localBusy = false;
          localBusyText = "";
          renderInPlace();
        }
      });

      root.querySelector("#btnQuickReset")?.addEventListener("click", () => { activeSheet = "reset"; renderSheet(); });
    }

    if (screen === "settings") {
      root.querySelector("#setRowMode")?.addEventListener("click", (e) => {
        if (!e.target.closest(".info-btn")) openModeDropdown(e.currentTarget);
      });
      root.querySelector("#setRowTheme")?.addEventListener("click", (e) => openThemeDropdown(e.currentTarget));
      root.querySelector("#setRowOrbSize")?.addEventListener("click", (e) => openOrbSizeDropdown(e.currentTarget));

      root.querySelector("#setToggleAuto")?.addEventListener("click", async (e) => {
        const next = !(state.preferences?.auto_connect);
        e.currentTarget.classList.toggle("on", next);
        try {
          await api("/api/preferences/save", "POST", { auto_connect: next });
          showToast(next ? "Автоподключение включено" : "Автоподключение выключено");
        } catch (err) {
          e.currentTarget.classList.toggle("on", !next);
          showToast(err.message, "err");
        }
      });

      root.querySelector("#setRowUpdate")?.addEventListener("click", () => { activeSheet = "update"; renderSheet(); });
      root.querySelector("#setRowDiag")?.addEventListener("click", () => { activeSheet = "diag"; renderSheet(); });
      root.querySelector("#setRowLogs")?.addEventListener("click", async () => {
        activeSheet = "logs";
        renderSheet();
        try {
          const res = await api("/api/diagnostics/logs");
          logsText = res.logs || "Лог пуст.";
          if (activeSheet === "logs") renderSheet();
        } catch (err) {
          logsText = `Ошибка чтения логов: ${err.message}`;
          if (activeSheet === "logs") renderSheet();
        }
      });
      root.querySelector("#setRowOnboarding")?.addEventListener("click", () => {
        onboardingActive = true;
        onboardingStep = 1;
        renderInPlace();
      });
      root.querySelector("#btnSettingsReset")?.addEventListener("click", () => { activeSheet = "reset"; renderSheet(); });
    }

    if (screen === "rules") {
      root.querySelector("#btnRulesModeDrop")?.addEventListener("click", (e) => openModeDropdown(e.currentTarget));
      root.querySelectorAll("[data-rsub]").forEach((btn) => {
        btn.addEventListener("click", () => {
          rulesSubTab = btn.dataset.rsub;
          const idx = Number(btn.dataset.ridx);
          const bg = root.querySelector("#rulesSegBg");
          if (bg) bg.style.transform = `translateX(${idx * 100}%)`;
          root.querySelectorAll("[data-rsub]").forEach((b) => b.classList.toggle("active", b === btn));
          const pane = root.querySelector("#rulesTabPane");
          if (pane) { pane.innerHTML = renderRulesContentHtml(); bindRulesPaneEvents(pane); }
        });
      });
      const pane = root.querySelector("#rulesTabPane");
      if (pane) bindRulesPaneEvents(pane);
    }

    if (screen === "traffic") {
      root.querySelector("#btnPauseConn")?.addEventListener("click", () => {
        connPaused = !connPaused;
        renderInPlace();
        showToast(connPaused ? "Обновление на паузе" : "Обновление возобновлено");
      });
      root.querySelectorAll("[data-cf]").forEach((btn) => {
        btn.addEventListener("click", () => {
          connFilter = btn.dataset.cf;
          const idx = Number(btn.dataset.cidx);
          const bg = root.querySelector("#connSegBg");
          if (bg) bg.style.transform = `translateX(${idx * 100}%)`;
          root.querySelectorAll("[data-cf]").forEach((b) => b.classList.toggle("active", b === btn));
          const pane = root.querySelector("#trafficListPane");
          if (pane) { pane.innerHTML = renderTrafficListHtml(); bindTrafficListEvents(pane); }
        });
      });
      root.querySelector("#inpConnSearch")?.addEventListener("input", (e) => {
        connSearch = e.target.value;
        const pane = root.querySelector("#trafficListPane");
        if (pane) { pane.innerHTML = renderTrafficListHtml(); bindTrafficListEvents(pane); }
      });
      const pane = root.querySelector("#trafficListPane");
      if (pane) bindTrafficListEvents(pane);
    }

    if (screen === "servers") {
      root.querySelector("#btnPingAll")?.addEventListener("click", async () => {
        if (pingingProxies) return;
        pingingProxies = true;
        renderInPlace();
        try {
          const res = await api("/api/proxies/ping", "POST");
          showToast(res.message || "Замер задержки выполнен");
        } catch (err) {
          showToast(err.message, "warn");
        } finally {
          pingingProxies = false;
          renderInPlace();
        }
      });

      root.querySelector("#btnOpenImport")?.addEventListener("click", () => { activeSheet = "import"; renderSheet(); });
      root.querySelector("#btnOpenNewSrv")?.addEventListener("click", () => openNewServerEditor());

      root.querySelectorAll("[data-pick-srv]").forEach((el) => {
        el.addEventListener("click", async (e) => {
          if (e.target.closest("button")) return;
          const tag = el.dataset.pickSrv;
          await pickServerTag(tag);
        });
      });

      root.querySelectorAll("[data-srv-toggle]").forEach((btn) => {
        btn.addEventListener("click", async (e) => {
          e.stopPropagation();
          const id = btn.dataset.srvToggle;
          const next = structuredClone(state.profiles_file);
          const item = next.profiles.find((p) => p.id === id);
          if (item) item.enabled = !item.enabled;
          await saveProfiles(next, false);
        });
      });

      root.querySelectorAll("[data-srv-edit]").forEach((btn) => {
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

      root.querySelectorAll("[data-srv-del]").forEach((btn) => {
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
    }

    if (screen === "faq") {
      root.querySelectorAll("[data-faq]").forEach((btn) => {
        btn.addEventListener("click", () => {
          const i = Number(btn.dataset.faq);
          openFaq = openFaq === i ? -1 : i;
          root.querySelectorAll("[data-faq-item]").forEach((item) => {
            item.classList.toggle("open", Number(item.dataset.faqItem) === openFaq);
          });
        });
      });
    }
  }

  function bindRulesPaneEvents(pane) {
    const r = ensureRulesDraft();
    const isSel = r.routing_mode !== "global";

    const refreshPane = () => {
      updateShellChrome();
      const sc = currentPageEl?.querySelector(".page-scroll");
      if (sc) sc.classList.toggle("has-dirty", rulesDirty);
      pane.innerHTML = renderRulesContentHtml();
      bindRulesPaneEvents(pane);
    };

    const addDomain = async () => {
      const inp = pane.querySelector("#inpNewDomain");
      const raw = (inp?.value || "").trim();
      if (!raw) return;
      try {
        const norm = await api("/api/rules/normalize", "POST", { input: raw });
        if (!norm.value) { showToast("Некорректный домен или IP", "err"); return; }
        if (norm.kind === "ip") {
          const arr = isSel ? r.vpn_ip_cidrs : r.global_bypass.bypass_ip_cidrs;
          if (!arr.includes(norm.value)) arr.unshift(norm.value);
          if (isSel) r.direct_ip_cidrs = r.direct_ip_cidrs.filter((x) => x !== norm.value);
        } else {
          const arr = isSel ? r.vpn_domain_suffixes : r.global_bypass.bypass_domain_suffixes;
          if (!arr.includes(norm.value)) arr.unshift(norm.value);
          if (isSel) r.direct_domain_suffixes = r.direct_domain_suffixes.filter((x) => x !== norm.value);
        }
        rulesDirty = true;
        refreshPane();
        showToast(`Добавлено: ${norm.value}`);
      } catch (e) { showToast(e.message, "err"); }
    };

    pane.querySelector("#btnAddDomain")?.addEventListener("click", addDomain);
    pane.querySelector("#inpNewDomain")?.addEventListener("keydown", (e) => { if (e.key === "Enter") addDomain(); });

    pane.querySelector("#rulesSearchInput")?.addEventListener("input", (e) => {
      rulesSearch = e.target.value;
      const box = pane.querySelector("#rulesDomainLists");
      if (box) {
        const tmp = document.createElement("div");
        tmp.innerHTML = renderRulesContentHtml();
        const fresh = tmp.querySelector("#rulesDomainLists");
        if (fresh) {
          box.innerHTML = fresh.innerHTML;
          bindRulesDomainDeletions(pane, refreshPane);
        }
      }
    });

    bindRulesDomainDeletions(pane, refreshPane);

    const addKeyword = () => {
      const val = (pane.querySelector("#newKeyword")?.value || "").trim().toLowerCase();
      if (!val) return;
      const arr = isSel ? r.vpn_domain_keywords : r.global_bypass.bypass_domain_keywords;
      if (!arr.includes(val)) {
        arr.unshift(val);
        rulesDirty = true;
        refreshPane();
      }
    };
    pane.querySelector("#btnAddKeyword")?.addEventListener("click", addKeyword);
    pane.querySelector("#newKeyword")?.addEventListener("keydown", (e) => { if (e.key === "Enter") addKeyword(); });

    // Apps tab
    const addAppByName = (name) => {
      const clean = String(name || "").trim();
      if (!clean) return;
      const arr = isSel ? r.vpn_process_names : r.global_bypass.bypass_process_names;
      if (!arr.includes(clean)) {
        arr.unshift(clean);
        rulesDirty = true;
        refreshPane();
        showToast(`Добавлена программа: ${clean}`);
      }
    };
    pane.querySelector("#btnPickExe")?.addEventListener("click", async () => {
      try {
        const res = await api("/api/rules/pick-exe", "POST");
        if (res.name) addAppByName(res.name);
      } catch (e) { showToast(e.message, "err"); }
    });
    pane.querySelector("#btnAddApp")?.addEventListener("click", () => addAppByName(pane.querySelector("#newAppName")?.value));
    pane.querySelector("#newAppName")?.addEventListener("keydown", (e) => { if (e.key === "Enter") addAppByName(e.target.value); });
    pane.querySelectorAll("[data-del-app]").forEach((b) => b.addEventListener("click", () => {
      if (isSel) r.vpn_process_names = r.vpn_process_names.filter((x) => x !== b.dataset.delApp);
      else r.global_bypass.bypass_process_names = r.global_bypass.bypass_process_names.filter((x) => x !== b.dataset.delApp);
      rulesDirty = true; refreshPane();
    }));

    // Direct tab
    const addDirect = async () => {
      const raw = (pane.querySelector("#inpNewDirect")?.value || "").trim();
      if (!raw) return;
      try {
        const norm = await api("/api/rules/normalize", "POST", { input: raw });
        if (!norm.value) { showToast("Некорректный домен или IP", "err"); return; }
        if (norm.kind === "ip") {
          if (!r.direct_ip_cidrs.includes(norm.value)) r.direct_ip_cidrs.unshift(norm.value);
          r.vpn_ip_cidrs = r.vpn_ip_cidrs.filter((x) => x !== norm.value);
        } else {
          if (!r.direct_domain_suffixes.includes(norm.value)) r.direct_domain_suffixes.unshift(norm.value);
          r.vpn_domain_suffixes = r.vpn_domain_suffixes.filter((x) => x !== norm.value);
        }
        rulesDirty = true; refreshPane();
        showToast(`Всегда напрямую: ${norm.value}`);
      } catch (e) { showToast(e.message, "err"); }
    };
    pane.querySelector("#btnAddDirect")?.addEventListener("click", addDirect);
    pane.querySelector("#inpNewDirect")?.addEventListener("keydown", (e) => { if (e.key === "Enter") addDirect(); });
    pane.querySelectorAll("[data-del-dcidr]").forEach((b) => b.addEventListener("click", () => {
      r.direct_ip_cidrs = r.direct_ip_cidrs.filter((x) => x !== b.dataset.delDcidr);
      rulesDirty = true; refreshPane();
    }));
    pane.querySelectorAll("[data-del-ddom]").forEach((b) => b.addEventListener("click", () => {
      r.direct_domain_suffixes = r.direct_domain_suffixes.filter((x) => x !== b.dataset.delDdom);
      rulesDirty = true; refreshPane();
    }));

    // Rule-sets tab
    pane.querySelectorAll("[data-toggle-rs]").forEach((b) => b.addEventListener("click", () => {
      const id = b.dataset.toggleRs;
      const arr = isSel ? r.enabled_rule_sets : r.global_bypass.bypass_rule_sets;
      const idx = arr.indexOf(id);
      const turnedOn = idx < 0;
      if (turnedOn) arr.push(id);
      else arr.splice(idx, 1);
      b.classList.toggle("on", turnedOn);
      b.classList.toggle("blue", !isSel && turnedOn);
      rulesDirty = true;
      updateShellChrome();
      const sc = currentPageEl?.querySelector(".page-scroll");
      if (sc) sc.classList.toggle("has-dirty", rulesDirty);
    }));

    pane.querySelector("#btnUpdateRuleSets")?.addEventListener("click", async () => {
      state.updating_rule_sets = true;
      refreshPane();
      try {
        const res = await api("/api/rulesets/update", "POST");
        showToast(res.message || "Списки обновлены");
      } catch (e) { showToast(e.message, "err"); }
      finally { renderInPlace(); }
    });
  }

  function bindRulesDomainDeletions(pane, refreshPane) {
    const r = ensureRulesDraft();
    const isSel = r.routing_mode !== "global";
    pane.querySelectorAll("[data-del-cidr]").forEach((b) => b.addEventListener("click", () => {
      if (isSel) r.vpn_ip_cidrs = r.vpn_ip_cidrs.filter((x) => x !== b.dataset.delCidr);
      else r.global_bypass.bypass_ip_cidrs = r.global_bypass.bypass_ip_cidrs.filter((x) => x !== b.dataset.delCidr);
      rulesDirty = true; refreshPane();
    }));
    pane.querySelectorAll("[data-del-suffix]").forEach((b) => b.addEventListener("click", () => {
      if (isSel) r.vpn_domain_suffixes = r.vpn_domain_suffixes.filter((x) => x !== b.dataset.delSuffix);
      else r.global_bypass.bypass_domain_suffixes = r.global_bypass.bypass_domain_suffixes.filter((x) => x !== b.dataset.delSuffix);
      rulesDirty = true; refreshPane();
    }));
    pane.querySelectorAll("[data-del-exact]").forEach((b) => b.addEventListener("click", () => {
      if (isSel) r.vpn_domains = r.vpn_domains.filter((x) => x !== b.dataset.delExact);
      else r.global_bypass.bypass_domains = r.global_bypass.bypass_domains.filter((x) => x !== b.dataset.delExact);
      rulesDirty = true; refreshPane();
    }));
    pane.querySelectorAll("[data-del-kw]").forEach((b) => b.addEventListener("click", () => {
      if (isSel) r.vpn_domain_keywords = r.vpn_domain_keywords.filter((x) => x !== b.dataset.delKw);
      else r.global_bypass.bypass_domain_keywords = r.global_bypass.bypass_domain_keywords.filter((x) => x !== b.dataset.delKw);
      rulesDirty = true; refreshPane();
    }));
  }

  function bindTrafficListEvents(pane) {
    pane.querySelectorAll("[data-route-target]").forEach((btn) => {
      btn.addEventListener("click", async () => {
        if (localBusy || state.is_busy) return;
        const target = btn.dataset.routeTarget;
        const action = btn.dataset.routeAction;
        localBusy = true;
        localBusyText = "Применяем маршрут…";
        btn.disabled = true;
        try {
          const res = await api("/api/rules/route-target", "POST", { target, action });
          const prevRules = res.prev_rules;
          showToast(res.message || "Маршрут обновлён", "ok", prevRules ? async () => {
            try {
              await api("/api/rules/save", "POST", prevRules);
              showToast("Изменение отменено");
              renderInPlace();
            } catch (e) { showToast(e.message, "err"); }
          } : null);
          await pollConnections();
        } catch (err) {
          showToast(err.message, "err");
        } finally {
          localBusy = false;
          localBusyText = "";
          if (activeScreen === "traffic") {
            const p = currentPageEl?.querySelector("#trafficListPane");
            if (p) { p.innerHTML = renderTrafficListHtml(); bindTrafficListEvents(p); }
          }
        }
      });
    });
  }

  /* ==================== BOTTOM SHEETS ==================== */
  function openNewServerEditor() {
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
  }

  function closeSheet() {
    activeSheet = null;
    document.getElementById("sheetBackdrop").classList.remove("open");
  }

  function formatReleaseNotesHtml(rawNotes) {
    const text = String(rawNotes || "").trim();
    if (!text) return `<div style="color:var(--w-muted);">Описание изменений доступно на странице релиза GitHub.</div>`;
    const lines = text.split(/\r?\n/).map((l) => l.trim()).filter(Boolean);
    const items = lines.map((line) => {
      const cleaned = line.replace(/^[-*•]\s+/, "").replace(/^#+\s+/, "");
      if (line.startsWith("#")) {
        return `<div style="font-weight:700;color:var(--w-text);margin-top:4px;">${esc(cleaned)}</div>`;
      }
      return `<div class="changelog-line"><span class="changelog-dot"></span><span>${esc(cleaned)}</span></div>`;
    });
    return items.join("");
  }

  function renderSheet() {
    const bd = document.getElementById("sheetBackdrop");
    const panel = document.getElementById("sheetPanel");
    if (!activeSheet || onboardingActive || !state) {
      bd.classList.remove("open");
      return;
    }

    let html = `<div class="sheet-handle"></div>`;

    if (activeSheet === "update") {
      const upd = state.update_info;
      const hasUpd = !!(upd && upd.has_update);
      const curVer = state.version || "1.0.0";
      const checkedStr = upd?.checked_at ? new Date(upd.checked_at).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" }) : "";

      html += `
        <div class="sheet-head">
          <div class="sheet-title">${hasUpd ? "Доступно обновление" : "Обновление"}</div>
          <button type="button" id="btnCloseSheet" class="sheet-close">${ICONS.close}</button>
        </div>
        <div class="release-badge-row">
          ${hasUpd
            ? `<span class="ver-pill mono">v${esc(curVer)} → v${esc(upd.latest_version)}</span><span style="font-size:11.5px;color:var(--w-muted);">GitHub Release · SHA-256</span>`
            : `<span class="ver-pill ok mono">✓ v${esc(curVer)}</span><span style="font-size:11.5px;color:var(--w-muted);">${upd?.error ? "Ошибка проверки" : "Актуальная версия"}</span>`}
        </div>
        ${hasUpd ? `
          <div style="font-size:11px;font-weight:600;text-transform:uppercase;letter-spacing:0.05em;color:var(--w-subtle);margin-bottom:6px;">Что нового в v${esc(upd.latest_version)}</div>
          <div class="changelog-box">${formatReleaseNotesHtml(upd.release_notes)}</div>
        ` : `
          <div class="changelog-box">
            ${upd?.error
              ? `<span class="error-text">${esc(upd.error)}</span>`
              : `<div>Установлена последняя версия SkrepaTunnel.${checkedStr ? ` Проверено в ${esc(checkedStr)}.` : ""}</div>`}
          </div>
        `}
        <div class="update-meta">Автопроверка при запуске и раз в 24 часа</div>
        <div style="display:flex;gap:8px;margin-top:12px;">
          ${hasUpd ? `
            <button type="button" id="btnCloseSheet2" class="primary-btn secondary" style="flex:0 0 34%;">Позже</button>
            ${upd.asset_url
              ? `<button type="button" id="btnInstallUpdate" class="primary-btn" style="flex:1;" ${state.installing_update ? "disabled" : ""}>${state.installing_update ? `<span class="spinner"></span><span>Устанавливаем…</span>` : `Установить v${esc(upd.latest_version)}`}</button>`
              : `<a href="${esc(upd.release_url)}" target="_blank" rel="noreferrer" class="primary-btn" style="flex:1;">Открыть на GitHub</a>`}
          ` : `
            <button type="button" id="btnCheckUpdateManual" class="primary-btn" style="flex:1;" ${state.checking_update ? "disabled" : ""}>${state.checking_update ? `<span class="spinner"></span><span>Проверяем GitHub…</span>` : "Проверить обновления"}</button>
          `}
        </div>
        ${hasUpd && upd.asset_url && upd.release_url ? `<a href="${esc(upd.release_url)}" target="_blank" rel="noreferrer" class="primary-btn secondary" style="margin-top:8px;height:36px;font-size:12px;">Открыть релиз на GitHub</a>` : ""}`;
    } else if (activeSheet === "import") {
      html += `
        <div class="sheet-head">
          <div class="sheet-title">Импорт по ссылке</div>
          <button type="button" id="btnCloseSheet" class="sheet-close">${ICONS.close}</button>
        </div>
        <div style="font-size:12px;color:var(--w-muted);margin-bottom:10px;">Поддерживаются <span class="mono">hy2://</span>, <span class="mono">vless://</span> и <span class="mono">anytls://</span>.</div>
        <textarea id="uriTextarea" class="glass-textarea mono" rows="4" placeholder="hy2://password@example.com:443/?sni=example.com#MyServer"></textarea>
        <div class="error-text hidden" id="uriErr" style="margin-top:6px;"></div>
        <div style="display:flex;gap:8px;margin-top:12px;">
          <button type="button" id="btnCloseSheet2" class="primary-btn secondary" style="flex:0 0 36%;">Отмена</button>
          <button type="button" id="btnUriSubmit" class="primary-btn" style="flex:1;">Импортировать</button>
        </div>`;
    } else if (activeSheet === "editor" && editorProfile) {
      const p = editorProfile;
      const proto = p.protocol || "hysteria2";
      const pMeta = PROTOCOLS[proto] || PROTOCOLS.hysteria2;
      const fpBlock = `
        <div class="field">
          <label>Отпечаток TLS</label>
          <select id="fFp" class="glass-select">
            ${["chrome", "safari", "firefox", "edge"].map((f) => `<option value="${f}" ${p.fingerprint === f ? "selected" : ""}>${f[0].toUpperCase() + f.slice(1)}</option>`).join("")}
          </select>
        </div>`;

      let extra = "";
      if (proto === "hysteria2") {
        extra = `
          <div class="field"><label>Пароль Hysteria 2</label><input type="password" id="fPass" class="glass-input" value="${esc(p.password)}" /></div>
          <div class="field"><label>Salamander (необязательно)</label><input type="password" id="fObfs" class="glass-input" value="${esc(p.obfs_password)}" /></div>
          <div class="field-grid">
            <div class="field"><label>Порты (Hop)</label><input type="text" id="fPorts" class="glass-input mono" value="${esc(p.server_ports)}" placeholder="20000:40000" /></div>
            <div class="field" style="max-width:110px;"><label>Интервал</label><input type="text" id="fHop" class="glass-input mono" value="${esc(p.hop_interval || "30s")}" /></div>
          </div>
          <div class="field-grid">
            <div class="field"><label>Отдача (Мбит/с)</label><input type="number" id="fUp" class="glass-input mono" value="${Number(p.up_mbps || 0)}" /></div>
            <div class="field"><label>Загрузка (Мбит/с)</label><input type="number" id="fDown" class="glass-input mono" value="${Number(p.down_mbps || 0)}" /></div>
          </div>`;
      } else if (proto === "anytls") {
        extra = `<div class="field"><label>Пароль AnyTLS</label><input type="password" id="fPass" class="glass-input" value="${esc(p.password)}" /></div>${fpBlock}`;
      } else if (proto === "vless_httpupgrade") {
        extra = `
          <div class="field"><label>UUID</label><input type="password" id="fUuid" class="glass-input mono" value="${esc(p.uuid)}" /></div>
          <div class="field"><label>Путь (Path)</label><input type="text" id="fPath" class="glass-input mono" value="${esc(p.path || "/")}" placeholder="/ws" /></div>
          ${fpBlock}`;
      } else if (proto === "vless_reality") {
        extra = `
          <div class="field"><label>UUID</label><input type="password" id="fUuid" class="glass-input mono" value="${esc(p.uuid)}" /></div>
          <div class="field"><label>Public Key (pbk)</label><input type="text" id="fPbk" class="glass-input mono" value="${esc(p.reality_public_key)}" /></div>
          <div class="field"><label>Short ID (sid)</label><input type="text" id="fSid" class="glass-input mono" value="${esc(p.reality_short_id)}" /></div>
          ${fpBlock}`;
      }

      html += `
        <div class="sheet-head">
          <div class="sheet-title">${editorIsNew ? "Новый сервер" : "Настройки сервера"}</div>
          <button type="button" id="btnCloseSheet" class="sheet-close">${ICONS.close}</button>
        </div>
        <div class="sheet-scroll">
          <div class="field"><label>Название</label><input type="text" id="fName" class="glass-input" value="${esc(p.name)}" placeholder="Название сервера" /></div>
          <div class="field">
            <label>Протокол</label>
            <select id="fProto" class="glass-select">
              ${Object.entries(PROTOCOLS).map(([k, v]) => `<option value="${k}" ${proto === k ? "selected" : ""}>${esc(v.name)}</option>`).join("")}
            </select>
            <div class="field-help">${esc(pMeta.desc)}</div>
          </div>
          <div class="field-grid">
            <div class="field"><label>Адрес (IP или домен)</label><input type="text" id="fServer" class="glass-input mono" value="${esc(p.server)}" placeholder="example.com" /></div>
            <div class="field" style="max-width:96px;"><label>Порт</label><input type="number" id="fPort" class="glass-input mono" value="${Number(p.server_port || 443)}" /></div>
          </div>
          <div class="field"><label>SNI</label><input type="text" id="fSni" class="glass-input mono" value="${esc(p.sni)}" placeholder="example.com" /></div>
          ${extra}
          <div class="field"><label>Заметка</label><input type="text" id="fNotes" class="glass-input" value="${esc(p.notes)}" placeholder="Необязательно" /></div>
          <div class="error-text hidden" id="fErr"></div>
          <div style="display:flex;gap:8px;margin-top:4px;">
            <button type="button" id="btnCloseSheet2" class="primary-btn secondary" style="flex:0 0 36%;">Отмена</button>
            <button type="button" id="btnSaveServer" class="primary-btn" style="flex:1;">Сохранить</button>
          </div>
        </div>`;
    } else if (activeSheet === "diag") {
      html += `
        <div class="sheet-head">
          <div class="sheet-title">Проверка серверов</div>
          <button type="button" id="btnCloseSheet" class="sheet-close">${ICONS.close}</button>
        </div>
        <div style="font-size:12px;color:var(--w-muted);margin-bottom:10px;">Проверяет каждый включённый сервер: внешний IP, доступность и отклик.</div>
        <pre class="code-box mono" id="diagOutputBox">${esc(state.transport_test_output || "Нажми «Запустить проверку», чтобы протестировать включённые серверы.")}</pre>
        <button type="button" id="btnRunDiag" class="primary-btn" style="margin-top:12px;" ${state.running_transport_test ? "disabled" : ""}>
          ${state.running_transport_test ? `<span class="spinner"></span><span>Проверяем (10–30 сек)…</span>` : "Запустить проверку"}
        </button>`;
    } else if (activeSheet === "logs") {
      html += `
        <div class="sheet-head">
          <div class="sheet-title">Журнал событий</div>
          <div style="display:flex;gap:6px;">
            <button type="button" id="btnRefreshLogs" class="sheet-close" title="Обновить">${ICONS.refresh}</button>
            <button type="button" id="btnCloseSheet" class="sheet-close">${ICONS.close}</button>
          </div>
        </div>
        <pre class="code-box mono" id="logsCodeBox">${esc(logsText || "Загружаем логи…")}</pre>
        <div style="display:flex;gap:8px;margin-top:12px;">
          <button type="button" id="btnCopyLogs" class="primary-btn" style="flex:1;" ${!logsText ? "disabled" : ""}>Копировать логи</button>
          <button type="button" id="btnCloseSheet2" class="primary-btn secondary" style="flex:0 0 34%;">Закрыть</button>
        </div>`;
    } else if (activeSheet === "reset") {
      html += `
        <div style="text-align:center;padding:4px 0 2px;">
          <div style="width:46px;height:46px;border-radius:50%;margin:0 auto 10px;background:var(--w-red-soft);color:var(--w-red);display:flex;align-items:center;justify-content:center;font-size:20px;">🛟</div>
          <div class="sheet-title" style="margin-bottom:6px;">Восстановить сеть?</div>
          <div style="font-size:12.5px;color:var(--w-muted);margin-bottom:16px;line-height:1.45;">
            Выключит VPN, снимет правила Kill Switch (${esc(state.firewall_name || "Firewall")}) и очистит кэш DNS.
          </div>
          <div style="display:flex;gap:8px;">
            <button type="button" id="btnCloseSheet" class="primary-btn secondary" style="flex:1;">Отмена</button>
            <button type="button" id="btnConfirmReset" class="primary-btn danger" style="flex:1;">Сбросить сеть</button>
          </div>
        </div>`;
    }

    panel.innerHTML = html;
    bd.classList.add("open");
    bindSheetEvents(panel);
  }

  function bindSheetEvents(panel) {
    panel.querySelector("#btnCloseSheet")?.addEventListener("click", closeSheet);
    panel.querySelector("#btnCloseSheet2")?.addEventListener("click", closeSheet);

    panel.querySelector("#btnCheckUpdateManual")?.addEventListener("click", async () => {
      if (state.checking_update) return;
      state.checking_update = true;
      renderSheet();
      try {
        const res = await api("/api/update/check", "POST");
        showToast(res.message || "Проверка завершена");
      } catch (err) {
        showToast(err.message, "err");
      } finally {
        renderSheet();
        renderInPlace();
      }
    });

    panel.querySelector("#btnInstallUpdate")?.addEventListener("click", async () => {
      if (state.installing_update) return;
      state.installing_update = true;
      renderSheet();
      try {
        const res = await api("/api/update/install", "POST");
        showToast(res.message || "Установщик обновления запущен");
        closeSheet();
      } catch (err) {
        showToast(err.message, "err");
      } finally {
        renderSheet();
      }
    });

    panel.querySelector("#btnUriSubmit")?.addEventListener("click", async () => {
      const raw = (panel.querySelector("#uriTextarea")?.value || "").trim();
      if (!raw) return;
      try {
        const res = await api("/api/profiles/parse-uri", "POST", { uri: raw });
        editorIsNew = true;
        editorProfile = res.profile;
        activeSheet = "editor";
        renderSheet();
      } catch (err) {
        const el = panel.querySelector("#uriErr");
        if (el) { el.textContent = err.message; el.classList.remove("hidden"); }
      }
    });

    const syncEditor = () => {
      if (!editorProfile) return;
      editorProfile.name = panel.querySelector("#fName")?.value || "";
      editorProfile.protocol = panel.querySelector("#fProto")?.value || "hysteria2";
      editorProfile.server = panel.querySelector("#fServer")?.value || "";
      editorProfile.server_port = parseInt(panel.querySelector("#fPort")?.value, 10) || 443;
      editorProfile.sni = panel.querySelector("#fSni")?.value || "";
      editorProfile.notes = panel.querySelector("#fNotes")?.value || "";
      if (panel.querySelector("#fPass")) editorProfile.password = panel.querySelector("#fPass").value;
      if (panel.querySelector("#fObfs")) editorProfile.obfs_password = panel.querySelector("#fObfs").value;
      if (panel.querySelector("#fPorts")) editorProfile.server_ports = panel.querySelector("#fPorts").value;
      if (panel.querySelector("#fHop")) editorProfile.hop_interval = panel.querySelector("#fHop").value;
      if (panel.querySelector("#fUp")) editorProfile.up_mbps = parseInt(panel.querySelector("#fUp").value, 10) || 0;
      if (panel.querySelector("#fDown")) editorProfile.down_mbps = parseInt(panel.querySelector("#fDown").value, 10) || 0;
      if (panel.querySelector("#fUuid")) editorProfile.uuid = panel.querySelector("#fUuid").value;
      if (panel.querySelector("#fPath")) editorProfile.path = panel.querySelector("#fPath").value;
      if (panel.querySelector("#fPbk")) editorProfile.reality_public_key = panel.querySelector("#fPbk").value;
      if (panel.querySelector("#fSid")) editorProfile.reality_short_id = panel.querySelector("#fSid").value;
      if (panel.querySelector("#fFp")) editorProfile.fingerprint = panel.querySelector("#fFp").value;
    };

    panel.querySelector("#fProto")?.addEventListener("change", () => { syncEditor(); renderSheet(); });
    panel.querySelector("#btnSaveServer")?.addEventListener("click", async () => {
      syncEditor();
      const p = editorProfile;
      p.name = p.name.trim();
      p.server = p.server.trim();
      p.sni = p.sni.trim();
      p.server_ports = (p.server_ports || "").trim().replace(/-/g, ":");
      p.hop_interval = (p.hop_interval || "").trim();

      const showErr = (m) => {
        const el = panel.querySelector("#fErr");
        if (el) { el.textContent = m; el.classList.remove("hidden"); }
      };
      if (!p.name || !p.server) return showErr("Укажи название и адрес сервера.");
      if ((p.protocol === "hysteria2" || p.protocol === "anytls") && !p.password) return showErr("Укажи пароль.");
      if ((p.protocol === "vless_httpupgrade" || p.protocol === "vless_reality") && !p.uuid) return showErr("Укажи UUID.");
      if (p.protocol === "vless_reality" && (!p.reality_public_key || !p.reality_short_id)) return showErr("Укажи Public Key и Short ID.");

      const next = structuredClone(state.profiles_file || { default_profile_id: "", profiles: [] });
      next.profiles = next.profiles || [];
      if (editorIsNew) {
        next.profiles.push(p);
      } else {
        const idx = next.profiles.findIndex((x) => x.id === p.id);
        if (idx >= 0) next.profiles[idx] = p;
        else next.profiles.push(p);
      }
      closeSheet();
      await saveProfiles(next, true);
    });

    panel.querySelector("#btnRunDiag")?.addEventListener("click", async () => {
      state.running_transport_test = true;
      state.transport_test_output = "Проверяем включённые серверы (10–30 секунд)…";
      renderSheet();
      try {
        await api("/api/diagnostics/test-transports", "POST");
      } catch (err) {
        showToast(err.message, "err");
      } finally {
        if (activeSheet === "diag") renderSheet();
      }
    });

    panel.querySelector("#btnRefreshLogs")?.addEventListener("click", async () => {
      try {
        const res = await api("/api/diagnostics/logs");
        logsText = res.logs || "Лог пуст.";
        if (activeSheet === "logs") renderSheet();
      } catch (err) { showToast(err.message, "err"); }
    });

    panel.querySelector("#btnCopyLogs")?.addEventListener("click", async () => {
      try {
        await navigator.clipboard.writeText(logsText || "");
        showToast("Логи скопированы");
      } catch {
        showToast("Не удалось скопировать", "err");
      }
    });

    panel.querySelector("#btnConfirmReset")?.addEventListener("click", async () => {
      closeSheet();
      localBusy = true;
      localBusyText = "Восстанавливаем сеть…";
      renderInPlace();
      try {
        const res = await api("/api/emergency-reset", "POST");
        showToast(res.message || "Сеть восстановлена");
      } catch (err) {
        showToast(err.message, "err");
      } finally {
        localBusy = false;
        localBusyText = "";
        renderInPlace();
      }
    });
  }

  /* ==================== FIRST-RUN ONBOARDING ==================== */
  function renderOnboarding() {
    const layer = document.getElementById("onboardingLayer");
    if (!onboardingActive || !state) {
      layer.classList.add("hidden");
      return;
    }
    layer.classList.remove("hidden");
    const isAdmin = !!state.status?.is_admin;
    const mode = currentMode();
    const hasSrv = (state.profiles_file?.profiles || []).some((p) => p.enabled);

    let body = "";
    if (onboardingStep === 1) {
      body = `
        <div style="flex:1;display:flex;flex-direction:column;justify-content:center;gap:14px;">
          <div style="text-align:center;">
            <div style="font-size:20px;font-weight:700;margin-bottom:6px;">Добро пожаловать</div>
            <div style="font-size:12.5px;color:var(--w-muted);line-height:1.45;">Настроим системный компонент для работы туннеля и Kill Switch (${esc(state.firewall_name || "Firewall")}).</div>
          </div>
          <div class="list-group">
            <div class="list-row">
              <div class="row-stack"><div class="row-title">Системный компонент</div><div class="row-sub">Демон sing-box и права туннеля</div></div>
              <span style="font-weight:700;color:${isAdmin ? "var(--w-green)" : "var(--w-muted)"};">${isAdmin ? "✓ Готово" : "Нужна настройка"}</span>
            </div>
            <div class="list-row">
              <div class="row-stack"><div class="row-title">Локальные базы правил</div><div class="row-sub">21 готовый список на устройстве</div></div>
              <span style="font-weight:700;color:var(--w-green);">✓ Готово</span>
            </div>
          </div>
          ${!isAdmin ? `<button type="button" id="obRunSetup" class="primary-btn" ${setupRunning ? "disabled" : ""}>${setupRunning ? `<span class="spinner"></span><span>Настраиваем систему…</span>` : "Настроить систему автоматически"}</button>` : ""}
        </div>
        <div style="display:flex;gap:8px;">
          <button type="button" id="obSkip" class="primary-btn secondary" style="flex:0 0 38%;">Пропустить</button>
          <button type="button" id="obNext1" class="primary-btn" style="flex:1;">Далее</button>
        </div>`;
    } else if (onboardingStep === 2) {
      body = `
        <div style="flex:1;display:flex;flex-direction:column;justify-content:center;gap:12px;">
          <div style="text-align:center;">
            <div style="font-size:19px;font-weight:700;margin-bottom:5px;">Выбери режим работы</div>
            <div style="font-size:12.5px;color:var(--w-muted);">Режим можно сменить в любой момент в Настройках.</div>
          </div>
          <div class="glass-card ob-card ${mode === "selective" ? "selected-cyan" : ""}" data-ob-mode="selective">
            <div style="display:flex;justify-content:space-between;align-items:center;">
              <span style="font-size:14px;font-weight:700;">Исключения через VPN</span>
              <span class="srv-check" style="${mode === "selective" ? "background:var(--w-cyan);color:#061524;" : ""}">${ICONS.check}</span>
            </div>
            <div class="ob-route-row"><span style="color:var(--w-muted);">Весь трафик</span><span style="font-weight:600;color:var(--w-muted);">Напрямую</span></div>
            <div class="ob-route-row"><span style="color:var(--w-muted);">Исключения</span><span style="font-weight:700;color:var(--w-green);">Через VPN</span></div>
          </div>
          <div class="glass-card ob-card ${mode === "global" ? "selected-blue" : ""}" data-ob-mode="global">
            <div style="display:flex;justify-content:space-between;align-items:center;">
              <span style="font-size:14px;font-weight:700;">Исключения без VPN</span>
              <span class="srv-check" style="${mode === "global" ? "background:var(--w-accent);color:#fff;" : ""}">${ICONS.check}</span>
            </div>
            <div class="ob-route-row"><span style="color:var(--w-muted);">Весь трафик</span><span style="font-weight:700;color:var(--w-green);">Через VPN</span></div>
            <div class="ob-route-row"><span style="color:var(--w-muted);">Исключения</span><span style="font-weight:600;color:var(--w-muted);">Напрямую</span></div>
          </div>
        </div>
        <div style="display:flex;gap:8px;">
          <button type="button" id="obBack2" class="primary-btn secondary" style="flex:0 0 34%;">Назад</button>
          <button type="button" id="obNext2" class="primary-btn" style="flex:1;">Далее</button>
        </div>`;
    } else {
      body = `
        <div style="flex:1;display:flex;flex-direction:column;justify-content:center;gap:12px;">
          <div style="text-align:center;">
            <div style="font-size:19px;font-weight:700;margin-bottom:5px;">Добавь первый сервер</div>
            <div style="font-size:12.5px;color:var(--w-muted);">Вставь ссылку <span class="mono">hy2://</span>, <span class="mono">vless://</span> или <span class="mono">anytls://</span>.</div>
          </div>
          ${hasSrv ? `<div class="glass-card" style="padding:12px 14px;color:var(--w-green);font-weight:600;font-size:12.5px;text-align:center;">✓ Сервер уже настроен и готов к работе</div>` : `
            <textarea id="obUri" class="glass-textarea mono" rows="4" placeholder="hy2://password@example.com:443/?sni=example.com#MyServer"></textarea>
            <div class="error-text hidden" id="obUriErr"></div>
            <button type="button" id="obImportBtn" class="primary-btn">Импортировать сервер</button>`}
        </div>
        <div style="display:flex;gap:8px;">
          <button type="button" id="obBack3" class="primary-btn secondary" style="flex:0 0 34%;">Назад</button>
          <button type="button" id="obFinish" class="primary-btn" style="flex:1;">Готово</button>
        </div>`;
    }

    layer.innerHTML = `
      <div class="ob-dots">
        <span class="ob-dot ${onboardingStep === 1 ? "active" : ""}"></span>
        <span class="ob-dot ${onboardingStep === 2 ? "active" : ""}"></span>
        <span class="ob-dot ${onboardingStep === 3 ? "active" : ""}"></span>
      </div>
      ${body}`;

    const finishOb = async () => {
      onboardingActive = false;
      layer.classList.add("hidden");
      try { await api("/api/onboarding/complete", "POST"); } catch {}
      renderInPlace();
    };

    layer.querySelector("#obSkip")?.addEventListener("click", finishOb);
    layer.querySelector("#obFinish")?.addEventListener("click", finishOb);
    layer.querySelector("#obNext1")?.addEventListener("click", () => { onboardingStep = 2; renderOnboarding(); });
    layer.querySelector("#obBack2")?.addEventListener("click", () => { onboardingStep = 1; renderOnboarding(); });
    layer.querySelector("#obNext2")?.addEventListener("click", () => { onboardingStep = 3; renderOnboarding(); });
    layer.querySelector("#obBack3")?.addEventListener("click", () => { onboardingStep = 2; renderOnboarding(); });

    layer.querySelector("#obRunSetup")?.addEventListener("click", async () => {
      await triggerQuickSetup();
      renderOnboarding();
    });

    layer.querySelectorAll("[data-ob-mode]").forEach((el) => {
      el.addEventListener("click", async () => {
        const m = el.dataset.obMode;
        if (m !== currentMode()) {
          try { await api("/api/mode/select", "POST", { mode: m }); } catch (e) { showToast(e.message, "err"); }
          renderOnboarding();
        }
      });
    });

    layer.querySelector("#obImportBtn")?.addEventListener("click", async () => {
      const raw = (layer.querySelector("#obUri")?.value || "").trim();
      if (!raw) return;
      try {
        const res = await api("/api/profiles/parse-uri", "POST", { uri: raw });
        const next = structuredClone(state.profiles_file || { default_profile_id: "", profiles: [] });
        next.profiles = next.profiles || [];
        next.profiles.push(res.profile);
        await saveProfiles(next, true);
        renderOnboarding();
      } catch (err) {
        const el = layer.querySelector("#obUriErr");
        if (el) { el.textContent = err.message; el.classList.remove("hidden"); }
      }
    });
  }

  /* ==================== LIVE POLLING (ZERO FLICKER!) ==================== */
  function patchLiveHomeTelemetry() {
    if (activeScreen !== "home" || !currentPageEl || !state) return;
    if (state.status.vpn_running && !localBusy && !state.is_busy) {
      const sub = currentPageEl.querySelector("#heroSubLabel");
      if (sub) sub.textContent = `Сессия ${formatDuration(state.vpn_started_at)}`;
      const sd = currentPageEl.querySelector("#spdDown");
      if (sd) sd.textContent = `↓ ${formatSpeed(state.download_bps)}`;
      const su = currentPageEl.querySelector("#spdUp");
      if (su) su.textContent = `↑ ${formatSpeed(state.upload_bps)}`;
    }
  }

  async function pollState() {
    try {
      const prevSig = state ? JSON.stringify({
        vpn: state.status.vpn_running,
        ks: state.status.killswitch_enabled,
        adm: state.status.is_admin,
        busy: state.is_busy,
        tag: state.active_outbound_tag,
        ip: state.ip_result?.ip,
        chkIp: state.checking_ip,
        mode: state.rules?.routing_mode,
        upd: state.update_info?.has_update ? state.update_info.latest_version : "",
        chkUpd: state.checking_update,
        instUpd: state.installing_update,
        diag: state.running_transport_test,
        rs: state.updating_rule_sets,
      }) : "";

      const snap = await api("/api/state");
      applySnapshot(snap);

      const nextSig = JSON.stringify({
        vpn: state.status.vpn_running,
        ks: state.status.killswitch_enabled,
        adm: state.status.is_admin,
        busy: state.is_busy,
        tag: state.active_outbound_tag,
        ip: state.ip_result?.ip,
        chkIp: state.checking_ip,
        mode: state.rules?.routing_mode,
        upd: state.update_info?.has_update ? state.update_info.latest_version : "",
        chkUpd: state.checking_update,
        instUpd: state.installing_update,
        diag: state.running_transport_test,
        rs: state.updating_rule_sets,
      });

      if (!currentPageEl) {
        renderInPlace();
      } else if (prevSig !== nextSig && !menuOpen && !isTypingInInput()) {
        renderInPlace();
      } else {
        patchLiveHomeTelemetry();
        if (activeSheet === "diag") {
          const box = document.getElementById("diagOutputBox");
          if (box && state.transport_test_output) box.textContent = state.transport_test_output;
        }
      }
    } catch {
      // Transient loopback poll failure; ignore
    }
  }

  function isTypingInInput() {
    const tag = document.activeElement?.tagName;
    return tag === "INPUT" || tag === "TEXTAREA" || tag === "SELECT";
  }

  async function pollConnections() {
    if (activeScreen !== "traffic" || connPaused || !state?.status?.clash_api_up) return;
    try {
      const resp = await api("/api/connections");
      connections = resp.connections || [];
      if (activeScreen === "traffic" && currentPageEl) {
        const vpnCnt = connections.filter(isConnVpn).length;
        const directCnt = connections.length - vpnCnt;
        const tAll = currentPageEl.querySelector("#tabConnAll");
        const tVpn = currentPageEl.querySelector("#tabConnVpn");
        const tDir = currentPageEl.querySelector("#tabConnDirect");
        if (tAll) tAll.textContent = `Все (${connections.length})`;
        if (tVpn) tVpn.textContent = `VPN (${vpnCnt})`;
        if (tDir) tDir.textContent = `Напрямую (${directCnt})`;
        const pane = currentPageEl.querySelector("#trafficListPane");
        if (pane) {
          pane.innerHTML = renderTrafficListHtml();
          bindTrafficListEvents(pane);
        }
      }
    } catch {
      // ignore
    }
  }

  /* ==================== GLOBAL BINDINGS & BOOTSTRAP ==================== */
  document.getElementById("sheetBackdrop").addEventListener("click", (e) => {
    if (e.target.id === "sheetBackdrop") closeSheet();
  });

  document.getElementById("btnDiscardRules").addEventListener("click", () => {
    rulesDraft = cloneRules(state.rules);
    rulesDirty = false;
    renderInPlace();
    showToast("Изменения отменены");
  });

  document.getElementById("btnApplyRules").addEventListener("click", saveRulesDraft);

  document.addEventListener("keydown", (e) => {
    if (e.key === "Escape") {
      if (menuOpen) closeDropdown();
      else if (activeSheet) closeSheet();
      else if (pinnedInfoBtn) hideInfoPopover();
    }
  });

  (async () => {
    await pollState();
    setInterval(pollState, 2200);
    setInterval(patchLiveHomeTelemetry, 1000);
    setInterval(pollConnections, 2500);
  })();
})();
