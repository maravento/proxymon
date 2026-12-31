<!DOCTYPE html>
<!--
Logview log viewer
FILE: logview/access.php
-->
<html lang="en">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>Logview — ProxyMon</title>
<style>
/* ── Reset & Base ─────────────────────────────────────────────── */
*{box-sizing:border-box;margin:0;padding:0}
html,body{height:100%;overflow:hidden}
body{
  font-family:'Segoe UI',system-ui,sans-serif;
  background:#f0f4f8;
  color:#1e2a35;
  display:flex;
  flex-direction:column;
  height:100vh;
  transition:background .2s,color .2s;
}
/* ── Dark mode ────────────────────────────────────────────────── */
html.dark body{background:#0f1117;color:#e2e8f0}
html.dark body .statsbar{background:#141721;color:#546e7a}
html.dark body .statsbar b{color:#e2e8f0}
html.dark body .logpath{color:#37474f}
html.dark body .table-wrap{background:#0f1117}
html.dark body tbody tr{border-bottom-color:#1a1f2e}
html.dark body tbody tr:hover{background:#1a1d2e}
html.dark body thead th{background:#1a1d2e;color:#607d8b;border-bottom-color:#0f1117}
html.dark body .col-ts{color:#546e7a}
html.dark body .col-client{color:#63b3ed}
html.dark body .col-method{color:#f6ad55}
html.dark body .col-url{color:#90a4ae}
html.dark body .col-bytes{color:#607d8b}
html.dark body .col-elapsed{color:#546e7a}
html.dark body .col-user{color:#b794f4}
html.dark body .h2{color:#68d391}
html.dark body .h3{color:#f6e05e}
html.dark body .h4{color:#fc8181}
html.dark body .h5{color:#feb2b2}
html.dark body .hx{color:#718096}
html.dark body .hl{background:#744210;color:#fefcbf}
html.dark body .empty-msg{color:#4a5568}
html.dark body .error-msg{background:#2d1515;color:#fc8181;border-color:#fc8181}
html.dark body .table-wrap::-webkit-scrollbar-track{background:#0f1117}
html.dark body .table-wrap::-webkit-scrollbar-thumb{background:#2d3748}
html.dark body .TCP_HIT{background:#1a3a1a;color:#68d391;border-color:#276749}
html.dark body .TCP_MISS{background:#2d1f40;color:#d6bcfa;border-color:#553c9a}
html.dark body .TCP_DENIED,html.dark body .TCP_DENIED_REPLY{background:#2d1515;color:#fc8181;border-color:#742a2a}
html.dark body .TCP_TUNNEL{background:#1a2a3a;color:#90cdf4;border-color:#2b6cb0}
html.dark body .TCP_MEM_HIT{background:#1a3a1a;color:#9ae6b4;border-color:#276749}
html.dark body .TCP_REFRESH_HIT{background:#2d2500;color:#f6e05e;border-color:#744210}
html.dark body .TCP_REFRESH_MISS{background:#2d1a26;color:#fbb6ce;border-color:#702459}
html.dark body .TCP_MISS_ABORTED{background:#2d1a1a;color:#fca5a5;border-color:#7f1d1d}
html.dark body .TCP_REFRESH_UNMODIFIED{background:#1a2d1a;color:#86efac;border-color:#166534}
html.dark body .TCP_REFRESH_MODIFIED{background:#1a1a2d;color:#93c5fd;border-color:#1e3a5f}
html.dark body .NONE_NONE{background:#1a1a1a;color:#6b7280;border-color:#374151}
html.dark body .pill-other{background:#1a1d2e;color:#718096;border-color:#2d3748}
html.dark body .grep-banner{background:#1a2a3a;border-color:#2b6cb0;color:#90cdf4}
html.dark body .grep-banner b{color:#63b3ed}

/* ── Toolbar ──────────────────────────────────────────────────── */
.toolbar{
  background:#1e2a35;
  padding:10px 16px;
  display:flex;
  align-items:center;
  gap:10px;
  flex-wrap:wrap;
  flex-shrink:0;
  border-bottom:3px solid #3498db;
}

.search-wrap{
  position:relative;
  flex:0 1 320px;
  min-width:200px;
  max-width:100%;
  display:flex;
  gap:6px;
  align-items:center;
}
.search-wrap input{
  flex:1;
  min-width:0;
  background:#253545;
  border:1px solid #3a4f63;
  color:#e6eef8;
  padding:8px 12px 8px 34px;
  border-radius:7px;
  font-size:13px;
  outline:none;
  transition:border-color .2s;
}
.search-wrap input::placeholder{color:#607d8b}
.search-wrap input:focus{border-color:#3498db}
.search-wrap .sicon{
  position:absolute;left:10px;top:50%;
  transform:translateY(-50%);
  color:#607d8b;font-size:13px;pointer-events:none;
}

/* Grep button */
.btn-grep{
  background:#1565c0;color:#fff;
  padding:7px 12px;border-radius:7px;font-size:12px;
  font-weight:600;cursor:pointer;border:none;
  transition:background .15s, box-shadow .15s;white-space:nowrap;
  display:flex;align-items:center;gap:5px;
}
.btn-grep:hover{background:#1976d2}
.btn-grep.grep-on{
  background:#e65100;color:#fff;
  box-shadow:0 0 0 2px #ffb74d;
  animation:grepPulse 2s infinite;
}
.btn-grep.grep-on:hover{background:#bf360c}
@keyframes grepPulse{
  0%,100%{box-shadow:0 0 0 2px #ffb74d}
  50%{box-shadow:0 0 0 4px rgba(230,81,0,.3)}
}

select{
  background:#253545;border:1px solid #3a4f63;
  color:#e6eef8;padding:8px 10px;border-radius:7px;
  font-size:12px;outline:none;cursor:pointer;
}
select option{background:#1e2a35}

.btn{
  padding:7px 14px;border-radius:7px;font-size:12px;
  font-weight:600;cursor:pointer;border:none;
  transition:background .15s;white-space:nowrap;
}
.btn-blue{background:#2980b9;color:#fff}
.btn-blue:hover{background:#3498db}

/* Live indicator */
.live-badge{
  display:flex;align-items:center;gap:6px;
  background:#1a3a1a;border:1px solid #2e7d32;
  padding:5px 11px;border-radius:99px;
  font-size:11px;font-weight:700;color:#66bb6a;
  white-space:nowrap;cursor:pointer;
  user-select:none;
}
.live-badge.paused{background:#3a1a1a;border-color:#7d2e2e;color:#ef9a9a}
.dot{width:7px;height:7px;border-radius:50%;background:#66bb6a}
.dot.pulse{animation:pulse 1.2s infinite}
.dot.paused{background:#ef9a9a;animation:none}
@keyframes pulse{0%,100%{opacity:1}50%{opacity:.25}}

/* ── Stats bar ────────────────────────────────────────────────── */
.statsbar{
  background:#253545;
  padding:6px 16px;
  display:flex;gap:18px;align-items:center;
  font-size:11px;color:#78909c;
  flex-shrink:0;flex-wrap:wrap;
}
.statsbar b{color:#e6eef8}
.cap-note{color:#ffb74d}
.stime{color:#66bb6a;font-weight:700}
.logpath{color:#546e7a;font-size:10px;margin-left:auto}

/* Grep mode banner */
.grep-banner{
  background:#e3f2fd;
  border-bottom:2px solid #90caf9;
  padding:6px 16px;
  font-size:12px;
  color:#1565c0;
  display:none;
  align-items:center;
  gap:10px;
  flex-shrink:0;
}
.grep-banner b{color:#0d47a1}
.grep-banner .close-grep{
  margin-left:auto;
  cursor:pointer;
  font-size:14px;
  color:#1565c0;
  background:none;
  border:none;
  font-weight:700;
}
.grep-banner .close-grep:hover{color:#c62828}

/* ── Table container ──────────────────────────────────────────── */
.table-wrap{
  flex:1;overflow:auto;
  background:#fff;
}

table{width:100%;border-collapse:collapse;font-size:12px}

thead{position:sticky;top:0;z-index:5}
thead th{
  background:#253545;color:#90a4ae;font-weight:600;
  padding:9px 12px;text-align:left;
  border-bottom:2px solid #1e2a35;
  white-space:nowrap;cursor:pointer;
  user-select:none;
}
thead th:hover{color:#3498db}
thead th .sort-arrow{color:#3498db;margin-left:3px;font-size:10px}

tbody tr{
  border-bottom:1px solid #f0f4f8;
  transition:background .1s;
}
tbody tr:hover{background:#f5f9ff}

tbody td{
  padding:7px 12px;white-space:nowrap;
  max-width:260px;overflow:hidden;text-overflow:ellipsis;
}

/* Column colors */
.col-ts{color:#78909c;font-size:11px}
.col-client{font-weight:600;color:#1565c0}
.col-method{font-weight:600;color:#e65100}
.col-url{color:#37474f;max-width:300px}
.col-bytes{color:#546e7a}
.col-elapsed{color:#78909c}
.col-user{color:#6a1b9a}

/* Cache code pills */
.pill{display:inline-block;padding:2px 7px;border-radius:4px;font-size:10px;font-weight:700;letter-spacing:.3px}
.TCP_HIT{background:#e8f5e9;color:#2e7d32;border:1px solid #a5d6a7}
.TCP_MISS{background:#f3e5f5;color:#6a1b9a;border:1px solid #ce93d8}
.TCP_DENIED,.TCP_DENIED_REPLY{background:#ffebee;color:#c62828;border:1px solid #ef9a9a}
.TCP_TUNNEL{background:#e3f2fd;color:#1565c0;border:1px solid #90caf9}
.TCP_MEM_HIT{background:#e8f5e9;color:#1b5e20;border:1px solid #81c784}
.TCP_REFRESH_HIT{background:#fff8e1;color:#f57f17;border:1px solid #ffe082}
.TCP_REFRESH_MISS{background:#fce4ec;color:#880e4f;border:1px solid #f48fb1}
.TCP_MISS_ABORTED{background:#fff3e0;color:#bf360c;border:1px solid #ffcc80}
.TCP_REFRESH_UNMODIFIED{background:#f1f8e9;color:#33691e;border:1px solid #aed581}
.TCP_REFRESH_MODIFIED{background:#e8eaf6;color:#283593;border:1px solid #9fa8da}
.NONE_NONE{background:#eceff1;color:#455a64;border:1px solid #b0bec5}
.pill-other{background:#eceff1;color:#546e7a;border:1px solid #cfd8dc}

/* HTTP code colors */
.h2{color:#2e7d32;font-weight:700}
.h3{color:#f57f17;font-weight:700}
.h4{color:#c62828;font-weight:700}
.h5{color:#880e4f;font-weight:700}
.hx{color:#546e7a;font-weight:700}

/* Search highlight */
.hl{background:#fff176;border-radius:2px;color:#333}

/* Empty & error */
.empty-msg{
  text-align:center;padding:60px 20px;
  color:#90a4ae;
}
.empty-msg .big{font-size:40px;margin-bottom:10px}
.error-msg{
  background:#ffebee;color:#c62828;
  padding:12px 16px;font-size:13px;
  border-left:4px solid #c62828;margin:12px 16px;border-radius:4px;
}

/* New rows banner */
.new-banner{
  position:fixed;bottom:16px;right:16px;
  background:#2e7d32;color:#fff;
  padding:8px 16px;border-radius:8px;
  font-size:12px;font-weight:600;
  box-shadow:0 2px 8px rgba(0,0,0,.2);
  cursor:pointer;
  display:none;
  z-index:100;
}
.new-banner:hover{background:#388e3c}

/* Scrollbar */
.table-wrap::-webkit-scrollbar{width:6px;height:6px}
.table-wrap::-webkit-scrollbar-track{background:#f0f4f8}
.table-wrap::-webkit-scrollbar-thumb{background:#b0bec5;border-radius:3px}

/* Loading spinner */
.spinner{
  display:inline-block;width:12px;height:12px;
  border:2px solid rgba(255,255,255,.3);
  border-top-color:#fff;border-radius:50%;
  animation:spin .6s linear infinite;
  vertical-align:middle;
}
@keyframes spin{to{transform:rotate(360deg)}}
</style>
<script src="theme.js"></script>
</head>
<body>

<!-- ── Toolbar ──────────────────────────────────────────────────────── -->
<div class="toolbar">

  <div class="search-wrap">
    <span class="sicon">🔍</span>
    <input id="q" type="text"
      placeholder="Search logs…"
      aria-label="Search IP, URL, user, method or HTTP code"
      onkeydown="if(event.key==='Enter')grepSearch()">
    <button class="btn-grep" id="btnGrep" onclick="toggleGrep()" title="Search access.log and access.log.1">
      🔎 Search
    </button>
  </div>

  <select id="fCache">
    <option value="">All cache codes</option>
    <option value="TCP_HIT">TCP_HIT</option>
    <option value="TCP_MISS">TCP_MISS</option>
    <option value="TCP_MISS_ABORTED">TCP_MISS_ABORTED</option>
    <option value="TCP_DENIED">TCP_DENIED</option>
    <option value="TCP_DENIED_REPLY">TCP_DENIED_REPLY</option>
    <option value="TCP_TUNNEL">TCP_TUNNEL</option>
    <option value="TCP_MEM_HIT">TCP_MEM_HIT</option>
    <option value="TCP_REFRESH_HIT">TCP_REFRESH_HIT</option>
    <option value="TCP_REFRESH_MISS">TCP_REFRESH_MISS</option>
    <option value="TCP_REFRESH_UNMODIFIED">TCP_REFRESH_UNMODIFIED</option>
    <option value="TCP_REFRESH_MODIFIED">TCP_REFRESH_MODIFIED</option>
    <option value="NONE_NONE">NONE_NONE</option>
  </select>

  <select id="fHTTP">
    <option value="">All HTTP</option>
    <option>200</option>
    <option>206</option>
    <option>301</option>
    <option>302</option>
    <option>400</option>
    <option>403</option>
    <option>404</option>
    <option>500</option>
  </select>

  <select id="fLines" onchange="reload()">
    <option value="200">Last 200 lines</option>
    <option value="500">Last 500 lines</option>
    <option value="1000">Last 1,000 lines</option>
    <option value="2000">Last 2,000 lines</option>
    <option value="5000">Last 5,000 lines</option>
  </select>

  <select id="fInterval" onchange="changeInterval()">
    <option value="1000" selected>Refresh: 1s</option>
    <option value="3000">Refresh: 3s</option>
    <option value="5000">Refresh: 5s</option>
    <option value="10000">Refresh: 10s</option>
    <option value="30000">Refresh: 30s</option>
  </select>

  <button class="btn btn-blue" onclick="reload()">🔄 Reload</button>

  <div class="live-badge" id="liveBadge" onclick="toggleLive()" title="Click to pause/resume">
    <span class="dot pulse" id="liveDot"></span>
    <span id="liveLabel">LIVE</span>
  </div>

</div>

<!-- ── Grep mode banner ───────────────────────────────────────────────── -->
<div class="grep-banner" id="grepBanner">
  🔎 Search: <b id="grepTerm"></b> &nbsp;—&nbsp; <span id="grepCount">0</span> results in access.log and access.log.1<span id="grepCap" style="display:none">&nbsp;(latest 5000 only)</span>
  <button class="close-grep" onclick="closeGrep()" title="Back to live view">✕ Back to live</button>
</div>

<!-- ── Stats bar ─────────────────────────────────────────────────────── -->
<div class="statsbar" id="logStats">
  Showing <b id="sShown">0</b> of <b id="sTotal">0</b>
  <span id="sCapNote" class="cap-note" style="display:none"> (display limited to 1000 rows — refine your filter)</span>
  &nbsp;·&nbsp;
  HIT: <b id="sHit" style="color:#2e7d32">0</b>
  &nbsp;
  MISS: <b id="sMiss" style="color:#6a1b9a">0</b>
  &nbsp;
  DENIED: <b id="sDeny" style="color:#c62828">0</b>
  &nbsp;·&nbsp;
  <span class="stime" id="sTime">—</span>
  <span class="logpath" id="sPath"></span>
</div>

<!-- ── Table ─────────────────────────────────────────────────────────── -->
<div class="table-wrap" id="tableWrap">
  <div id="errorMsg"></div>
  <table id="mainTable">
    <thead>
      <tr id="headLog">
        <th onclick="sortBy('ts')">Timestamp <span class="sort-arrow" id="arr-ts"></span></th>
        <th onclick="sortBy('client')">IP Client <span class="sort-arrow" id="arr-client"></span></th>
        <th onclick="sortBy('cache_code')">Cache Code <span class="sort-arrow" id="arr-cache_code"></span></th>
        <th onclick="sortBy('http_code')">HTTP <span class="sort-arrow" id="arr-http_code"></span></th>
        <th onclick="sortBy('method')">Method <span class="sort-arrow" id="arr-method"></span></th>
        <th onclick="sortBy('url')">URL <span class="sort-arrow" id="arr-url"></span></th>
        <th onclick="sortBy('bytes')">Size <span class="sort-arrow" id="arr-bytes"></span></th>
        <th onclick="sortBy('elapsed')">ms <span class="sort-arrow" id="arr-elapsed"></span></th>
        <th onclick="sortBy('user')">User <span class="sort-arrow" id="arr-user"></span></th>
      </tr>
    </thead>
    <tbody id="tbody"></tbody>
  </table>
  <div id="emptyMsg" class="empty-msg" style="display:none">
    <div class="big" id="emptyIcon">📄</div>
    <div id="emptyText">No results for this search</div>
  </div>
</div>

<!-- ── New rows banner ───────────────────────────────────────────────── -->
<div class="new-banner" id="newBanner" onclick="jumpToTop()">
  ↑ <span id="newCount">0</span> new rows — click to view
</div>

<script>
// Spanish when the main browser language is Spanish, English otherwise.
// Keys are the English texts; a text without an entry is shown as written.
var ES=/^es\b/i.test((navigator.languages&&navigator.languages[0])||navigator.language||'')?{
  "Search logs…": "Buscar en los registros…",
  "Search IP, URL, user, method or HTTP code": "Buscar IP, URL, usuario, método o código HTTP",
  "Search access.log and access.log.1": "Buscar en access.log y access.log.1",
  "🔎 Search": "🔎 Buscar",
  "All cache codes": "Todos los códigos de caché",
  "All HTTP": "Todos los HTTP",
  "Last 200 lines": "Últimas 200 líneas",
  "Last 500 lines": "Últimas 500 líneas",
  "Last 1,000 lines": "Últimas 1000 líneas",
  "Last 2,000 lines": "Últimas 2000 líneas",
  "Last 5,000 lines": "Últimas 5000 líneas",
  "Refresh: 1s": "Actualizar: 1s",
  "Refresh: 3s": "Actualizar: 3s",
  "Refresh: 5s": "Actualizar: 5s",
  "Refresh: 10s": "Actualizar: 10s",
  "Refresh: 30s": "Actualizar: 30s",
  "🔄 Reload": "🔄 Recargar",
  "Click to pause/resume": "Clic para pausar o reanudar",
  "LIVE": "EN VIVO",
  "PAUSED": "EN PAUSA",
  "🔎 Search:": "🔎 Búsqueda:",
  "results in access.log and access.log.1": "resultados en access.log y access.log.1",
  "(latest 5000 only)": "(solo los 5000 más recientes)",
  "✕ Back to live": "✕ Volver a en vivo",
  "Back to live view": "Volver a la vista en vivo",
  "Showing": "Mostrando",
  "of": "de",
  "(display limited to 1000 rows — refine your filter)": "(se muestran 1000 filas como máximo: ajuste el filtro)",
  "DENIED:": "DENEGADAS:",
  "Timestamp": "Fecha y hora",
  "IP Client": "IP del cliente",
  "Cache Code": "Código de caché",
  "Method": "Método",
  "Size": "Tamaño",
  "User": "Usuario",
  "No results for this search": "Sin resultados para esta búsqueda",
  "new rows — click to view": "filas nuevas: clic para verlas",
  "Loading...": "Cargando...",
  "Searching...": "Buscando...",
  "Searching access.log and access.log.1...": "Buscando en access.log y access.log.1...",
  "✕ Live mode": "✕ Modo en vivo",
  "Exit search, back to live view": "Salir de la búsqueda y volver a la vista en vivo",
  "Cannot reach api.php": "No se puede conectar con api.php",
  "Log file not found.": "No se encontró el archivo de registro.",
  "Log file not readable. Check server permissions.": "No se puede leer el archivo de registro. Revise los permisos del servidor.",
  "Invalid search term. Only alphanumeric characters, dots, dashes, colons, slashes and @ are allowed.": "Término de búsqueda no válido. Solo se admiten letras, números, puntos, guiones, dos puntos, barras y @.",
  "Cannot search the log: grep could not start.": "No se puede buscar en el registro: grep no pudo iniciarse.",
  "Search exceeded the 20-second limit. No results returned.": "La búsqueda superó el límite de 20 segundos. No hay resultados.",
  "Log file became unreadable.": "El archivo de registro dejó de poder leerse."
}:null;
function tx(text,values){
  var out=(ES&&ES[text])||String(text);
  return values?out.replace(/\{(\w+)\}/g,function(mark,key){return key in values?values[key]:mark}):out;
}
if(ES){
  document.documentElement.lang='es';
  var uiNodes=document.createTreeWalker(document.documentElement,NodeFilter.SHOW_TEXT);
  while(uiNodes.nextNode()){
    var uiText=uiNodes.currentNode.data.trim();
    if(ES[uiText])uiNodes.currentNode.data=uiNodes.currentNode.data.replace(uiText,ES[uiText]);
  }
  ['title','placeholder','aria-label','label'].forEach(function(name){
    document.querySelectorAll('['+name+']').forEach(function(node){
      if(ES[node.getAttribute(name)])node.setAttribute(name,ES[node.getAttribute(name)]);
    });
  });
}
</script>

<script>
// ── State ─────────────────────────────────────────────────────────────
var ALL = [];
var CUR = [];
var fileOffset = 0;
var fileId = '';
var liveOn = true;
var pollTimer = null;
var sortKey = 'ts';
var sortDir = -1;
var newRowCount = 0;
var isLoading = false;
var grepMode = false;
var viewVersion = 0;

var POLL_INTERVAL = 1000;
var MAX_ROWS = 5000;

// ── Helpers ───────────────────────────────────────────────────────────
function esc(s) {
  return String(s)
    .replace(/&/g,'&amp;')
    .replace(/</g,'&lt;')
    .replace(/>/g,'&gt;')
    .replace(/"/g,'&quot;')
    .replace(/'/g,'&#39;');
}

function hl(text, q) {
  if (!q) return esc(text);
  var re = new RegExp('(' + q.replace(/[.*+?^${}()|[\]\\]/g,'\\$&') + ')', 'gi');
  return String(text).split(re).map(function(part, index) {
    return index % 2 ? '<span class="hl">' + esc(part) + '</span>' : esc(part);
  }).join('');
}

function pillClass(c) {
  var known = ['TCP_HIT','TCP_MISS','TCP_DENIED','TCP_DENIED_REPLY','TCP_TUNNEL','TCP_MEM_HIT',
               'TCP_REFRESH_HIT','TCP_REFRESH_MISS','TCP_MISS_ABORTED',
               'TCP_REFRESH_UNMODIFIED','TCP_REFRESH_MODIFIED','NONE_NONE'];
  return known.indexOf(c) !== -1 ? c : 'pill-other';
}

function httpClass(h) {
  if (!h || h === '-') return 'hx';
  var n = parseInt(h);
  if (n >= 200 && n < 300) return 'h2';
  if (n >= 300 && n < 400) return 'h3';
  if (n >= 400 && n < 500) return 'h4';
  if (n >= 500) return 'h5';
  return 'hx';
}

function fmtBytes(b) {
  b = parseInt(b) || 0;
  if (b >= 1048576) return (b/1048576).toFixed(1) + ' MB';
  if (b >= 1024)    return Math.round(b/1024) + ' KB';
  return b + ' B';
}

function buildIndex(rows) {
  return rows.map(function(r) {
    r._idx = (r.ts + ' ' + r.client + ' ' + r.cache_code + ' ' + r.http_code + ' ' +
              r.method + ' ' + r.url + ' ' + r.user).toLowerCase();
    return r;
  });
}

// ── Initial load ──────────────────────────────────────────────────────
function reload() {
  if (isLoading) return;
  closeGrep(true);
  viewVersion++;
  isLoading = true;
  clearPoll();
  ALL = []; CUR = []; fileOffset = 0; fileId = '';
  newRowCount = 0;
  document.getElementById('tbody').innerHTML =
    '<tr><td colspan="9" style="text-align:center;padding:40px;color:#90a4ae">' + tx('Loading...') + '</td></tr>';
  document.getElementById('errorMsg').innerHTML = '';

  var lines = document.getElementById('fLines').value;

  fetch('api.php?lines=' + lines)
    .then(function(r){ return r.json(); })
    .then(function(data) {
      if (data.error) { showError(data.error); isLoading = false; return; }

      ALL = buildIndex(data.rows || []);
      fileOffset = data.offset || 0;
      fileId = data.file_id || '';

      document.getElementById('sPath').textContent = data.log_file || '';

      applyFilters();
      isLoading = false;
      if (liveOn) startPoll();
    })
    .catch(function(e) {
      showError(tx('Cannot reach api.php') + ' — ' + e.message);
      isLoading = false;
    });
}

// ── Grep search (access.log and .1) ──────────────────────────────────────────────
function toggleGrep() {
  if (grepMode) {
    closeGrep(false);
  } else {
    grepSearch();
  }
}

function grepSearch() {
  var q = document.getElementById('q').value.trim();
  if (!q) { reload(); return; }

  if (isLoading) return;
  viewVersion++;
  isLoading = true;
  clearPoll();
  ALL = []; CUR = [];
  newRowCount = 0;
  grepMode = true;

  var btn = document.getElementById('btnGrep');
  btn.innerHTML = '<span class="spinner"></span> ' + tx('Searching...');

  document.getElementById('tbody').innerHTML =
    '<tr><td colspan="9" style="text-align:center;padding:40px;color:#90a4ae">' + tx('Searching access.log and access.log.1...') + '</td></tr>';
  document.getElementById('errorMsg').innerHTML = '';

  fetch('api.php?grep=' + encodeURIComponent(q))
    .then(function(r){ return r.json(); })
    .then(function(data) {
      if (data.error) { isLoading = false; closeGrep(false); showError(data.error); return; }

      ALL = buildIndex(data.rows || []);
      fileOffset = data.offset || 0;

      document.getElementById('sPath').textContent = data.log_file || '';

      // Show grep banner
      var banner = document.getElementById('grepBanner');
      document.getElementById('grepTerm').textContent = q;
      document.getElementById('grepCount').textContent = ALL.length.toLocaleString();
      document.getElementById('grepCap').style.display = data.truncated ? 'inline' : 'none';
      banner.style.display = 'flex';

      applyFilters();
      isLoading = false;
      setGrepBtnOn();
      // No polling in grep mode
    })
    .catch(function(e) {
      isLoading = false;
      closeGrep(false);
      showError(tx('Cannot reach api.php') + ' — ' + e.message);
    });
}

function setGrepBtnOn() {
  var btn = document.getElementById('btnGrep');
  btn.classList.add('grep-on');
  btn.innerHTML = tx('✕ Live mode');
  btn.title = tx('Exit search, back to live view');
}

function resetGrepBtn() {
  var btn = document.getElementById('btnGrep');
  btn.classList.remove('grep-on');
  btn.innerHTML = tx('🔎 Search');
  btn.title = tx('Search access.log and access.log.1');
}

function closeGrep(silent) {
  grepMode = false;
  document.getElementById('grepBanner').style.display = 'none';
  resetGrepBtn();
  if (!silent) reload();
}

// ── Polling ───────────────────────────────────────────────────────────
function startPoll() {
  clearPoll();
  pollTimer = setInterval(poll, POLL_INTERVAL);
}

function clearPoll() {
  if (pollTimer) { clearInterval(pollTimer); pollTimer = null; }
}

var pollInFlight = false;
function poll() {
  if (!liveOn || grepMode || isLoading || pollInFlight) return;
  pollInFlight = true;
  var pollVersion = viewVersion;

  var tableWrap = document.getElementById('tableWrap');
  var scrollPos = tableWrap.scrollTop;

  fetch('api.php?since=' + fileOffset + '&fileid=' + encodeURIComponent(fileId))
    .then(function(r){ return r.json(); })
    .then(function(data) {
      if (pollVersion !== viewVersion || !liveOn) return;
      if (typeof data.offset === 'number') fileOffset = data.offset;
      if (data.file_id) fileId = data.file_id;

      if (data.rotated) {
        ALL = [];
        newRowCount = 0;
        applyFilters(0);
      }

      if (!data.rows || data.rows.length === 0) return;

      var newRows = buildIndex(data.rows);

      newRows.reverse();

      ALL = newRows.concat(ALL);
      if (ALL.length > MAX_ROWS) ALL = ALL.slice(0, MAX_ROWS);
      newRowCount += newRows.length;

      applyFilters(newRows.length);

      if (scrollPos > 60) {
        tableWrap.scrollTop = scrollPos;
        showNewBanner();
      }
    })
    .catch(function(){})
    .finally(function(){ pollInFlight = false; });
}

function toggleLive() {
  liveOn = !liveOn;
  var badge = document.getElementById('liveBadge');
  var dot   = document.getElementById('liveDot');
  var lbl   = document.getElementById('liveLabel');
  if (liveOn) {
    badge.className = 'live-badge';
    dot.className   = 'dot pulse';
    lbl.textContent = tx('LIVE');
    if (!grepMode) startPoll();
  } else {
    badge.className = 'live-badge paused';
    dot.className   = 'dot paused';
    lbl.textContent = tx('PAUSED');
    clearPoll();
  }
}

// ── Filters & Render ──────────────────────────────────────────────────
function applyFilters(newCount) {
  var q  = (document.getElementById('q').value || '').toLowerCase().trim();
  var fc = document.getElementById('fCache').value;
  var fh = document.getElementById('fHTTP').value;
  var t0 = performance.now();

  var res = ALL;
  // In grep mode, don't re-filter by search text (already done server-side)
  if (!grepMode && q) res = res.filter(function(r){ return r._idx.indexOf(q) !== -1; });
  if (fc) res = res.filter(function(r){ return r.cache_code === fc; });
  if (fh) res = res.filter(function(r){ return r.http_code === fh; });

  CUR = res.slice();
  sortRows(CUR);
  var elapsed = (performance.now() - t0).toFixed(1);
  document.getElementById('sTime').textContent = elapsed + ' ms';

  updateStats();
  renderTable(q, (q || fc || fh || sortKey !== 'ts' || sortDir !== -1) ? 0 : (newCount || 0));
}

function updateStats() {
  var RENDER_CAP = 1000;
  var shown = Math.min(CUR.length, RENDER_CAP);
  document.getElementById('sShown').textContent = shown.toLocaleString();
  document.getElementById('sTotal').textContent = ALL.length.toLocaleString();
  document.getElementById('sCapNote').style.display = (CUR.length > RENDER_CAP) ? '' : 'none';
  document.getElementById('sHit').textContent =
    ALL.filter(function(r){return r.cache_code.indexOf('HIT')!==-1;}).length.toLocaleString();
  document.getElementById('sMiss').textContent =
    ALL.filter(function(r){return r.cache_code.indexOf('MISS')!==-1;}).length.toLocaleString();
  document.getElementById('sDeny').textContent =
    ALL.filter(function(r){return r.cache_code.indexOf('DENIED')!==-1;}).length.toLocaleString();
}

function rowHTML(r, q, rowClass) {
  return '<tr class="' + rowClass + '">' +
    '<td class="col-ts">'     + hl(r.ts, q) + '</td>' +
    '<td class="col-client">' + hl(r.client, q)      + '</td>' +
    '<td><span class="pill ' + pillClass(r.cache_code) + '">' + hl(r.cache_code, q) + '</span></td>' +
    '<td class="' + httpClass(r.http_code) + '">'   + hl(r.http_code, q) + '</td>' +
    '<td class="col-method">' + hl(r.method, q)      + '</td>' +
    '<td class="col-url" title="' + esc(r.url) + '">' + hl(r.url, q) + '</td>' +
    '<td class="col-bytes">'  + fmtBytes(r.bytes)    + '</td>' +
    '<td class="col-elapsed">'+ hl(String(r.elapsed), q) + '</td>' +
    '<td class="col-user">'   + hl(r.user, q)        + '</td>' +
  '</tr>';
}

function renderTable(q, animateFirst) {
  var tbody = document.getElementById('tbody');
  var empty = document.getElementById('emptyMsg');
  q = q || '';
  animateFirst = animateFirst || 0;

  if (!CUR.length) {
    tbody.innerHTML = '';
    empty.style.display = 'block';
    return;
  }
  empty.style.display = 'none';

  var RENDER_CAP = 1000; // keep in sync with RENDER_CAP in updateStats()

  if (animateFirst > 0 && tbody.children.length === Math.min(CUR.length - animateFirst, RENDER_CAP)) {
    var html = '';
    for (var i = 0; i < animateFirst; i++) html += rowHTML(CUR[i], q, 'new-row');
    tbody.insertAdjacentHTML('afterbegin', html);
    while (tbody.children.length > RENDER_CAP) tbody.removeChild(tbody.lastElementChild);
    return;
  }

  tbody.innerHTML = CUR.slice(0, RENDER_CAP).map(function(r, i) {
    return rowHTML(r, q, i < animateFirst ? 'new-row' : '');
  }).join('');
}

// ── Sort ──────────────────────────────────────────────────────────────
function sortRows(rows) {
  var key = sortKey;
  // Rows arrive newest first, in log order
  if (key === 'ts') { if (sortDir === 1) rows.reverse(); return; }
  rows.sort(function(a, b) {
    var va = a[key], vb = b[key];
    if (key === 'bytes' || key === 'elapsed') { va = parseInt(va)||0; vb = parseInt(vb)||0; return (va - vb) * sortDir; }
    if (key === 'http_code') { va = parseInt(va)||0; vb = parseInt(vb)||0; return (va - vb) * sortDir; }
    va = String(va); vb = String(vb);
    return va < vb ? -sortDir : va > vb ? sortDir : 0;
  });
}

function sortBy(key) {
  if (sortKey === key) sortDir *= -1;
  else { sortKey = key; sortDir = -1; }

  document.querySelectorAll('.sort-arrow').forEach(function(el){ el.textContent = ''; });
  var arr = document.getElementById('arr-' + key);
  if (arr) arr.textContent = sortDir === -1 ? '▼' : '▲';

  applyFilters();
}

// ── New rows banner ───────────────────────────────────────────────────
function showNewBanner() {
  var banner = document.getElementById('newBanner');
  document.getElementById('newCount').textContent = newRowCount;
  banner.style.display = 'block';
}

function jumpToTop() {
  newRowCount = 0;
  applyFilters(0);
  requestAnimationFrame(function() {
    document.getElementById('tableWrap').scrollTop = 0;
    document.getElementById('newBanner').style.display = 'none';
  });
}

// ── Error display ─────────────────────────────────────────────────────
function showError(msg) {
  document.getElementById('errorMsg').innerHTML =
    '<div class="error-msg">⚠️ ' + esc(tx(msg)) + '</div>';
  document.getElementById('tbody').innerHTML = '';
}

function changeInterval() {
  POLL_INTERVAL = parseInt(document.getElementById('fInterval').value);
  if (liveOn && !grepMode) startPoll();
}

// ── Events ────────────────────────────────────────────────────────────
document.getElementById('q').addEventListener('input', function(){
  if (!grepMode) applyFilters();
});
document.getElementById('fCache').addEventListener('change', function(){ applyFilters(); });
document.getElementById('fHTTP').addEventListener('change', function(){ applyFilters(); });

// ── Init ──────────────────────────────────────────────────────────────
window.addEventListener('message', function(event) {
  if (event.source !== parent || event.origin !== location.origin) return;
  if (event.data.type !== 'logview-visibility') return;
  clearPoll();
  if (event.data.visible && liveOn && !grepMode) { poll(); startPoll(); }
});
reload();
</script>
</body>
</html>
