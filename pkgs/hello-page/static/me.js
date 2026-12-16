const $ = (id) => document.getElementById(id);

let state = null;
let xFilter = "all";
let techFilter = "all";

const BANGS = {
  g: "https://www.google.com/search?q=%s",
  x: "https://x.com/search?q=%s&f=live",
  gh: "https://github.com/search?q=%s",
  yt: "https://www.youtube.com/results?search_query=%s",
  hn: "https://hn.algolia.com/?q=%s",
  yf: "https://finance.yahoo.com/quote/%s",
};

function safeHttpUrl(raw) {
  if (typeof raw !== "string") return null;
  const s = raw.trim();
  if (!/^https?:\/\//i.test(s)) return null;
  try {
    const u = new URL(s);
    return u.protocol === "http:" || u.protocol === "https:" ? u.href : null;
  } catch (e) {
    return null;
  }
}

function unitPref() {
  try {
    const v = localStorage.getItem("me_unit");
    if (v === "c" || v === "f") return v;
  } catch (e) {}
  return (state && state.weather_unit) === "f" ? "f" : "c";
}

function fmtTemp(c) {
  if (c === null || c === undefined) return "--°";
  const u = unitPref();
  const val = u === "f" ? Math.round(c * 9 / 5 + 32) : Math.round(c);
  return `${val}°${u.toUpperCase()}`;
}

function fmtClock(zone, withSeconds) {
  try {
    const opts = {
      timeZone: zone,
      hour: "2-digit",
      minute: "2-digit",
      hourCycle: "h23",
    };
    if (withSeconds) opts.second = "2-digit";
    return new Intl.DateTimeFormat("en-GB", opts).format(new Date());
  } catch (e) {
    return "--:--";
  }
}

function fmtAgo(raw) {
  if (!raw) return "";
  const d = new Date(raw);
  if (Number.isNaN(d.getTime())) return "";
  const mins = Math.max(0, Math.round((Date.now() - d.getTime()) / 60000));
  if (mins < 60) return `${mins}m`;
  const hrs = Math.round(mins / 60);
  if (hrs < 48) return `${hrs}h`;
  return `${Math.round(hrs / 24)}d`;
}

function renderClocks() {
  if (!state) return;
  $("myPlaceLabel").textContent = (state.my_place || "LOCAL").toUpperCase();
  $("myClock").textContent = fmtClock(state.my_timezone, true);
  if (state.other_place && state.other_timezone) {
    $("otherClockWrap").hidden = false;
    $("otherPlaceLabel").textContent = state.other_place.toUpperCase();
    $("otherClock").textContent = fmtClock(state.other_timezone, false);
  }
  $("hudDate").textContent = new Intl.DateTimeFormat("en-GB", {
    timeZone: state.my_timezone || "UTC",
    weekday: "short",
    day: "2-digit",
    month: "short",
  }).format(new Date()).toUpperCase();
  $("unitBtn").textContent = `°${unitPref().toUpperCase()}`;
}

function renderQuotes(quotes) {
  const track = $("tickerTrack");
  track.textContent = "";
  if (!quotes || !quotes.length) {
    const span = document.createElement("span");
    span.className = "ticker-empty";
    span.textContent = "Market quotes unavailable";
    track.appendChild(span);
    return;
  }
  quotes.forEach((q) => {
    const a = document.createElement("a");
    a.className = "quote-pill";
    a.href = `https://finance.yahoo.com/quote/${encodeURIComponent(q.symbol)}`;
    a.target = "_blank";
    a.rel = "noopener noreferrer";

    const sym = document.createElement("span");
    sym.className = "q-sym";
    sym.textContent = q.symbol;

    const price = document.createElement("span");
    price.className = "q-price";
    price.textContent = q.price >= 1000 ? q.price.toLocaleString(undefined, { maximumFractionDigits: 0 }) : q.price.toFixed(2);

    const chg = document.createElement("span");
    const pct = Number(q.change_pct || 0);
    chg.className = `q-chg ${pct >= 0 ? "up" : "down"}`;
    chg.textContent = `${pct >= 0 ? "+" : ""}${pct.toFixed(2)}%`;

    a.append(sym, price, chg);
    track.appendChild(a);
  });
}

function renderSolar(w, zone) {
  const wrap = $("solarTrack");
  if (!w || !w.sunrise || !w.sunset) {
    wrap.hidden = true;
    return;
  }
  const toMin = (hm) => {
    const [h, m] = hm.split(":").map(Number);
    return Number.isFinite(h) && Number.isFinite(m) ? h * 60 + m : null;
  };
  const r = toMin(w.sunrise);
  const s = toMin(w.sunset);
  const nowMin = toMin(fmtClock(zone, false));
  if (r === null || s === null || nowMin === null || s <= r) {
    wrap.hidden = true;
    return;
  }
  const pct = Math.max(0, Math.min(100, ((nowMin - r) / (s - r)) * 100));
  wrap.hidden = false;
  $("solarFill").style.width = `${pct.toFixed(1)}%`;
  $("solarDot").style.left = `${pct.toFixed(1)}%`;
  $("solarRise").textContent = `↑ ${w.sunrise}`;
  $("solarSpan").textContent = w.daylight || "";
  $("solarSet").textContent = `↓ ${w.sunset}`;
}

function renderWeather(w, other) {
  if (w) {
    $("weatherLoc").textContent = (w.place || state.my_place || "LOCAL").toUpperCase();
    $("weatherTemp").textContent = fmtTemp(w.temp);
    $("weatherDesc").textContent = w.words || "clear";
    const wind = w.wind !== null && w.wind !== undefined ? `Wind ${w.wind} km/h` : "";
    const chg = w.daylight_change ? ` · ${w.daylight_change}` : "";
    $("weatherWind").textContent = `${wind}${chg}`.replace(/^ · /, "");
    renderSolar(w, state.my_timezone);
  }
  if (other && other.temp !== null && other.temp !== undefined) {
    $("weatherAlt").hidden = false;
    $("altLoc").textContent = other.place || state.other_place;
    $("altTemp").textContent = fmtTemp(other.temp);
    $("altDesc").textContent = other.words || "";
  }
}

function renderAurora(a) {
  const card = $("auroraCard");
  const badge = $("auroraBadge");
  if (!a || a.kp === null || a.kp === undefined) {
    $("kpVal").textContent = "--";
    badge.textContent = "NO DATA";
    $("auroraWords").textContent = "NOAA SWPC telemetry unavailable";
    $("auroraPeak").textContent = "";
    $("kpFill").style.width = "0%";
    return;
  }
  const kp = Number(a.kp);
  const pct = Math.max(4, Math.min(100, (kp / 9) * 100));
  $("kpVal").textContent = kp.toFixed(1);
  badge.textContent = `KP ${kp.toFixed(1)}`;
  $("auroraWords").textContent = a.words || (kp >= 4 ? "geomagnetic activity elevated" : "geomagnetic field quiet");
  $("auroraPeak").textContent = a.peak !== null && a.peak !== undefined
    ? `24h peak Kp ${a.peak}${a.peak_at ? ` (~${a.peak_at})` : ""}`
    : "";
  $("kpFill").style.width = `${pct.toFixed(1)}%`;
  card.classList.toggle("active", Boolean(a.worth_saying));
  badge.classList.toggle("hot", Boolean(a.worth_saying));
}

function renderXLinks() {
  const box = $("xGrid");
  box.textContent = "";
  const list = (state && state.x_links) || [];
  const filtered = xFilter === "all" ? list : list.filter((l) => l.group === xFilter || l.group === "feed");
  filtered.forEach((item) => {
    const href = safeHttpUrl(item && item.url);
    if (!href) return;
    const a = document.createElement("a");
    a.className = "x-link";
    a.href = href;
    a.target = "_blank";
    a.rel = "noopener noreferrer";
    const name = document.createElement("span");
    name.className = "x-name";
    name.textContent = item.name || href;
    const handle = document.createElement("span");
    handle.className = "x-handle";
    handle.textContent = item.handle || "";
    a.append(name, handle);
    box.appendChild(a);
  });
}

function renderNewsList(elId, items) {
  const ul = $(elId);
  ul.textContent = "";
  if (!items || !items.length) {
    const li = document.createElement("li");
    li.className = "news-empty";
    li.textContent = "No items available right now.";
    ul.appendChild(li);
    return;
  }
  items.forEach((item) => {
    const href = safeHttpUrl(item && item.url);
    if (!href) return;
    const li = document.createElement("li");
    li.className = "news-item";

    const a = document.createElement("a");
    a.className = "news-link";
    a.href = href;
    a.target = "_blank";
    a.rel = "noopener noreferrer";
    a.textContent = item.title;

    const meta = document.createElement("div");
    meta.className = "news-meta";
    if (item.source) {
      const src = document.createElement("span");
      src.className = "news-src";
      src.textContent = item.source;
      meta.appendChild(src);
    }
    if (item.points) {
      const pts = document.createElement("span");
      pts.textContent = `▲ ${item.points}`;
      meta.appendChild(pts);
    }
    const ago = fmtAgo(item.at);
    if (ago) {
      const t = document.createElement("span");
      t.textContent = ago;
      meta.appendChild(t);
    }
    const discuss = safeHttpUrl(item.discuss);
    if (discuss) {
      const d = document.createElement("a");
      d.className = "news-discuss";
      d.href = discuss;
      d.target = "_blank";
      d.rel = "noopener noreferrer";
      d.textContent = `${item.comments || 0} comments`;
      meta.appendChild(d);
    }
    li.append(a, meta);
    ul.appendChild(li);
  });
}

function renderTech() {
  const items = (state && state.tech_news) || [];
  const shown = techFilter === "all" ? items : items.filter((i) => i.source === techFilter);
  renderNewsList("techList", shown.slice(0, 12));
}

function renderAll() {
  if (!state) return;
  renderClocks();
  renderQuotes(state.quotes);
  renderWeather(state.weather, state.weather_other);
  renderAurora(state.aurora);
  renderXLinks();
  $("aiCount").textContent = String((state.ai_news || []).length);
  renderNewsList("aiList", state.ai_news);
  renderTech();
  $("stockCount").textContent = String((state.stock_news || []).length);
  renderNewsList("stockList", state.stock_news);
}

async function loadData() {
  $("statusDot").classList.add("busy");
  try {
    const res = await fetch("/api/me");
    if (!res.ok) throw new Error(`HTTP ${res.status}`);
    state = await res.json();
    renderAll();
  } catch (e) {
    /* keep last rendered data on transient failure */
  } finally {
    $("statusDot").classList.remove("busy");
  }
}

$("hudSearch").addEventListener("submit", (e) => {
  e.preventDefault();
  const q = $("hudInput").value.trim();
  if (!q) return;
  if (/^https?:\/\/\S+$/i.test(q)) {
    window.open(q, "_blank", "noopener,noreferrer");
    return;
  }
  const m = q.match(/^!([a-z]{1,2})\s+(.+)$/i);
  const tpl = (m && BANGS[m[1].toLowerCase()]) || BANGS.g;
  const term = m ? m[2] : q;
  window.open(tpl.replace("%s", encodeURIComponent(term)), "_blank", "noopener,noreferrer");
  $("hudInput").value = "";
});

$("xSearchForm").addEventListener("submit", (e) => {
  e.preventDefault();
  const q = $("xSearchInput").value.trim();
  if (!q) return;
  window.open(`https://x.com/search?q=${encodeURIComponent(q)}&f=live`, "_blank", "noopener,noreferrer");
  $("xSearchInput").value = "";
});

$("xTabs").addEventListener("click", (e) => {
  const btn = e.target.closest("button[data-group]");
  if (!btn) return;
  xFilter = btn.dataset.group;
  $("xTabs").querySelectorAll(".tab").forEach((b) => b.classList.toggle("active", b === btn));
  renderXLinks();
});

$("techTabs").addEventListener("click", (e) => {
  const btn = e.target.closest("button[data-src]");
  if (!btn) return;
  techFilter = btn.dataset.src;
  $("techTabs").querySelectorAll(".tab").forEach((b) => b.classList.toggle("active", b === btn));
  renderTech();
});

$("unitBtn").addEventListener("click", () => {
  const next = unitPref() === "c" ? "f" : "c";
  try { localStorage.setItem("me_unit", next); } catch (e) {}
  renderAll();
});

$("refreshBtn").addEventListener("click", loadData);

document.addEventListener("keydown", (e) => {
  if (e.key === "Escape" && document.activeElement === $("hudInput")) {
    $("hudInput").blur();
    return;
  }
  if (e.key === "/" && !e.metaKey && !e.ctrlKey && !e.altKey) {
    const tag = (document.activeElement && document.activeElement.tagName) || "";
    if (tag !== "INPUT" && tag !== "TEXTAREA") {
      e.preventDefault();
      $("hudInput").focus();
    }
  }
});

loadData();
setInterval(renderClocks, 1000);
setInterval(loadData, 300000);
