"use strict";

const $ = id => document.getElementById(id);
// English is the default UI language, regardless of the browser's locale.
const isHu = false;
const tr = (hu, en) => isHu ? hu : en;

function render(items) {
  $("items").replaceChildren();
  $("empty").hidden = items.length > 0;
  for (const item of items) {
    const row = document.createElement("div");
    row.className = "item";
    const type = document.createElement("span");
    type.className = "type";
    type.textContent = item.type;
    const details = document.createElement("div");
    details.className = "details";
    const title = document.createElement("strong");
    title.textContent = item.title || (() => { try { return new URL(item.url).hostname; } catch { return item.url; } })();
    const url = document.createElement("small");
    url.textContent = item.url;
    details.append(title, url);
    const sent = document.createElement("span");
    sent.className = item.sent ? "sent" : "pending";
    sent.textContent = item.sent ? "✓" : "…";
    sent.title = item.sent ? tr("Átadva", "Sent") : tr("Várakozik", "Pending");
    row.append(type, details, sent);
    $("items").append(row);
  }
}

async function refresh() {
  const data = await chrome.storage.local.get({ enabled: true, detected: [] });
  $("enabled").checked = data.enabled;
  render(data.detected);
  $("heading").textContent = tr("Felismert média", "Detected media");
  $("subtitle").textContent = tr("A böngészőben talált videóforrások", "Video sources found in your browser");
  $("clear").textContent = tr("Lista ürítése", "Clear list");
  $("bridge").textContent = tr("A StreamWelder helyi kapcsolatának ellenőrzése…", "Checking the local StreamWelder bridge…");
  try {
    const response = await fetch("http://127.0.0.1:18473/health", { method: "GET" });
    $("bridge").textContent = response.ok
      ? tr("StreamWelder kapcsolat aktív", "StreamWelder bridge online")
      : tr(`A StreamWelder válaszolt, de a kapcsolat nem kész (HTTP ${response.status})`, `StreamWelder responded, but the bridge is not ready (HTTP ${response.status})`);
    $("bridge").className = response.ok ? "bridge online" : "bridge offline";
  } catch {
    $("bridge").textContent = tr("StreamWelder nem fut vagy a helyi kapcsolat nem érhető el", "StreamWelder is not running or the local bridge is unavailable");
    $("bridge").className = "bridge offline";
  }
}

$("enabled").addEventListener("change", async event => {
  await chrome.storage.local.set({ enabled: event.target.checked });
});
$("clear").addEventListener("click", async () => {
  await chrome.storage.local.set({ detected: [] });
  render([]);
});
chrome.storage.onChanged.addListener(changes => {
  if (changes.detected) render(changes.detected.newValue || []);
  if (changes.enabled) $("enabled").checked = changes.enabled.newValue;
});
refresh();
