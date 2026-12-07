(() => {
"use strict";
if (window.__streamWelderFloatingGrabber) return;
window.__streamWelderFloatingGrabber = true;

const host = document.createElement("div");
host.id = "streamwelder-floating-grabber";
host.style.cssText = "all:initial;position:fixed;inset:0;z-index:2147483647;pointer-events:none;";
const shadow = host.attachShadow({ mode: "closed" });

shadow.innerHTML = `
<style>
:host{all:initial;position:fixed;inset:0;z-index:2147483647;pointer-events:none}
.fab,.panel{pointer-events:auto}
.fab{position:fixed;right:22px;bottom:22px;z-index:2147483647;width:58px;height:58px;box-sizing:border-box;border:0;border-radius:50%;padding:7px;display:none;align-items:center;justify-content:center;background:#211d2d;box-shadow:0 5px 22px #0007;cursor:grab;touch-action:none;user-select:none;-webkit-user-select:none}
.fab:active{cursor:grabbing}
.fab img{display:block;width:100%;height:100%;object-fit:contain;border-radius:50%;pointer-events:none;user-select:none;-webkit-user-drag:none}
.count{position:absolute;right:-3px;top:-4px;min-width:20px;height:20px;box-sizing:border-box;padding:0 4px;border:2px solid white;border-radius:12px;background:#24212d;color:white;display:flex;align-items:center;justify-content:center;font:700 10px Arial;pointer-events:none}
.panel{position:fixed;right:22px;bottom:92px;z-index:2147483647;width:min(390px,calc(100vw - 32px));max-height:60vh;overflow:auto;display:none;box-sizing:border-box;padding:10px;border:1px solid #51445f;border-radius:14px;background:#1d1928;color:#f5f1fb;box-shadow:0 8px 32px #0009;font:13px/1.4 Segoe UI,Arial}
.head{display:flex;align-items:center;justify-content:space-between;padding:5px 4px 11px;font-weight:800}.head-actions{display:flex;gap:6px;align-items:center}.clear{border:1px solid #51445f;border-radius:6px;background:#292337;color:#c9bddb;padding:5px 8px;cursor:pointer;font:11px Segoe UI,Arial}.feedback{min-height:16px;padding:2px 4px;color:#8ee0b2;font:11px Segoe UI,Arial}
.close,.act{border:1px solid #70446b;border-radius:6px;background:#39283f;color:#ffb1d0;padding:6px;cursor:pointer}
.entry{display:flex;align-items:center;gap:7px;margin:6px 0;padding:8px;border:1px solid #393147;border-radius:9px;background:#292337}
.kind{font-size:9px;font-weight:800;color:#ff9ac6}
.info{min-width:0;flex:1}
.info b,.info small{display:block;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;cursor:help;position:relative}.info b:hover::after,.info small:hover::after{content:attr(data-full);position:fixed;left:12px;top:12px;z-index:2147483647;max-width:min(520px,calc(100vw - 24px));padding:7px 9px;border:1px solid #655674;border-radius:7px;background:#17131f;color:#fff;box-shadow:0 4px 18px #000b;font:12px/1.4 Segoe UI,Arial;white-space:normal;overflow-wrap:anywhere;pointer-events:none}
.info b{font-size:11px}
.info small{font-size:10px;color:#a69bb7}
.actions{display:flex;gap:4px;flex-wrap:wrap}
.act{font-size:10px}
.act:disabled{opacity:.5}
.empty{padding:18px;text-align:center;color:#a69bb7}
</style>
<button class="fab" type="button" aria-label="StreamWelder Link Grabber" title="StreamWelder Link Grabber"><img alt=""><span class="count">0</span></button>
<section class="panel"><div class="head"><span>Detected media on this tab</span><div class="head-actions"><button class="clear" type="button">Clear list</button><button class="close" type="button" title="Close">×</button></div></div><div class="feedback" aria-live="polite"></div><div class="list"></div></section>`;

(document.documentElement || document).append(host);
const fab = shadow.querySelector(".fab");
const panel = shadow.querySelector(".panel");
const list = shadow.querySelector(".list");
const feedback = shadow.querySelector(".feedback");
let feedbackTimer = null;
function showFeedback(message) { feedback.textContent = message; clearTimeout(feedbackTimer); feedbackTimer = setTimeout(() => { feedback.textContent = ""; }, 1400); }
async function copyWithFeedback(button, value, originalLabel) { const ok = await copy(value); showFeedback(ok ? "Copied to clipboard" : "Copy failed"); button.textContent = ok ? "Copied!" : "Try again"; setTimeout(() => { if (button.isConnected) button.textContent = originalLabel; }, 1200); }
shadow.querySelector("img").src = chrome.runtime.getURL("icons/StreamWelder.png");

let items = [];
let drag = null;
let suppressClick = false;
const POSITION_KEY = "grabberPosition";

async function copy(value) {
  try { await navigator.clipboard.writeText(value); return true; }
  catch {
    const area = document.createElement("textarea");
    area.value = value;
    area.style.position = "fixed";
    area.style.opacity = "0";
    document.body.append(area);
    area.select();
    const copied = document.execCommand("copy");
    area.remove();
    return copied;
  }
}

function render() {
  fab.style.display = items.length ? "flex" : "none";
  fab.querySelector(".count").textContent = items.length > 99 ? "99+" : String(items.length);
  list.replaceChildren();

  if (!items.length) {
    const empty = document.createElement("div");
    empty.className = "empty";
    empty.textContent = "No media links detected on this tab.";
    list.append(empty);
    return;
  }

  for (const item of items) {
    const row = document.createElement("div");
    row.className = "entry";
    const kind = document.createElement("span");
    kind.className = "kind";
    kind.textContent = item.type;
    const info = document.createElement("div");
    info.className = "info";
    const name = document.createElement("b");
    name.textContent = item.title || (() => { try { return new URL(item.url).pathname.split("/").pop() || item.url; } catch { return item.url; } })();
    name.title = name.textContent;
    name.dataset.full = name.textContent;
    const url = document.createElement("small");
    url.textContent = item.url;
    url.title = item.url;
    url.dataset.full = item.url;
    info.append(name, url);
    const actions = document.createElement("div");
    actions.className = "actions";
    const send = document.createElement("button");
    send.className = "act";
    send.type = "button";
    send.textContent = item.sent ? "Sent" : "Send";
    send.disabled = !!item.sent;
    send.onclick = async () => {
      send.disabled = true;
      const result = await chrome.runtime.sendMessage({ action: "sendToStreamWelder", url: item.url });
      if (!result?.ok) { send.disabled = false; send.title = result?.error || "Could not send link"; }
    };
    const copyName = document.createElement("button");
    copyName.className = "act";
    copyName.type = "button";
    copyName.textContent = "Copy name";
    copyName.title = "Copy full name";
    copyName.onclick = () => copyWithFeedback(copyName, name.textContent, "Copy name");
    const copyUrl = document.createElement("button");
    copyUrl.className = "act";
    copyUrl.type = "button";
    copyUrl.textContent = "Copy URL";
    copyUrl.title = "Copy full URL";
    copyUrl.onclick = () => copyWithFeedback(copyUrl, item.url, "Copy URL");
    actions.append(send, copyName, copyUrl);
    row.append(kind, info, actions);
    list.append(row);
  }
}

async function sync() {
  const [response, config] = await Promise.all([
    chrome.runtime.sendMessage({ action: "getTabMedia" }),
    chrome.storage.local.get({ enabled: true, showFloatingGrabber: true })
  ]);
  items = response?.items || [];
  host.style.display = config.enabled && config.showFloatingGrabber ? "" : "none";
  render();
}

fab.addEventListener("click", () => {
  if (suppressClick) { suppressClick = false; return; }
  panel.style.display = panel.style.display === "block" ? "none" : "block";
});

shadow.querySelector(".clear").addEventListener("click", async () => {
  // Clear the visible list immediately; do not rely solely on a follow-up
  // tabs.sendMessage event, which may be missed while the page is navigating.
  const previousItems = items;
  items = [];
  render();
  const result = await chrome.runtime.sendMessage({ action: "clearTabMedia" });
  if (result?.ok) {
    showFeedback("List cleared");
  } else {
    items = previousItems;
    render();
    showFeedback(result?.error || "Could not clear list");
    void sync();
  }
});

shadow.querySelector(".close").addEventListener("click", () => { panel.style.display = "none"; });

fab.addEventListener("pointerdown", event => {
  if (event.button !== 0) return;
  event.preventDefault();
  const rect = fab.getBoundingClientRect();
  drag = { pointerId: event.pointerId, startX: event.clientX, startY: event.clientY, left: rect.left, top: rect.top, moved: false };
  window.addEventListener("pointermove", onPointerMove, true);
  window.addEventListener("pointerup", onPointerUp, true);
  window.addEventListener("pointercancel", onPointerUp, true);
});

function onPointerMove(event) {
  if (!drag || event.pointerId !== drag.pointerId) return;
  const dx = event.clientX - drag.startX;
  const dy = event.clientY - drag.startY;
  if (!drag.moved && Math.hypot(dx, dy) < 6) return;
  drag.moved = true;
  suppressClick = true;
  const left = Math.max(0, Math.min(window.innerWidth - fab.offsetWidth, drag.left + dx));
  const top = Math.max(0, Math.min(window.innerHeight - fab.offsetHeight, drag.top + dy));
  fab.style.left = left + "px";
  fab.style.top = top + "px";
  fab.style.right = "auto";
  fab.style.bottom = "auto";
  event.preventDefault();
}

function onPointerUp(event) {
  if (!drag || event.pointerId !== drag.pointerId) return;
  const wasDragged = drag.moved;
  drag = null;
  window.removeEventListener("pointermove", onPointerMove, true);
  window.removeEventListener("pointerup", onPointerUp, true);
  window.removeEventListener("pointercancel", onPointerUp, true);
  if (wasDragged) {
    suppressClick = true;
    const rect = fab.getBoundingClientRect();
    void chrome.storage.local.set({ [POSITION_KEY]: { left: rect.left, top: rect.top } });
    setTimeout(() => { suppressClick = false; }, 250);
  }
}

window.addEventListener("__streamwelder_spa_navigation", event => {
  const url = typeof event.detail === "string" ? event.detail : location.href;
  if (url !== location.href) return;
  void chrome.runtime.sendMessage({ action: "spaNavigation", url }).catch(() => {});
});

chrome.runtime.onMessage.addListener(message => {
  if (message?.action === "mediaUpdated") { items = message.items || []; render(); }
});

chrome.storage.onChanged.addListener(changes => {
  if (changes.enabled || changes.showFloatingGrabber) void sync();
});

void (async () => {
  const saved = await chrome.storage.local.get({ [POSITION_KEY]: null });
  const position = saved[POSITION_KEY];
  if (position && Number.isFinite(position.left) && Number.isFinite(position.top)) {
    const left = Math.max(0, Math.min(window.innerWidth - 58, position.left));
    const top = Math.max(0, Math.min(window.innerHeight - 58, position.top));
    fab.style.left = left + "px";
    fab.style.top = top + "px";
    fab.style.right = "auto";
    fab.style.bottom = "auto";
  }
  await sync();
})();
})();