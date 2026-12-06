"use strict";

const $ = id => document.getElementById(id);
let activeTabId = null;
let activeItems = [];

function render(items, autoSend) {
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
    const status = document.createElement("span");
    status.className = item.sent ? "sent" : "pending";
    status.textContent = item.sent ? "✓" : "…";
    status.title = item.sent ? "Sent" : "Pending";
    row.append(type, details, status);
    if (!autoSend && !item.sent) {
      const send = document.createElement("button");
      send.className = "send";
      send.textContent = "Send";
      send.dataset.sendUrl = item.url;
      send.title = "Send this link to StreamWelder";
      row.append(send);
    }
    $("items").append(row);
  }
}

async function refresh() {
  const [settings, tabs] = await Promise.all([
    chrome.storage.local.get({ enabled: true, autoSend: true }),
    chrome.tabs.query({ active: true, currentWindow: true })
  ]);
  activeTabId = tabs[0]?.id ?? null;
  $("enabled").checked = settings.enabled;
  $("autoSend").checked = settings.autoSend;
  $("modeDescription").textContent = settings.autoSend
    ? "Send detected links to StreamWelder automatically"
    : "Review detected links and send them manually";
  if (activeTabId !== null) {
    const result = await chrome.runtime.sendMessage({ action: "getTabMedia", tabId: activeTabId });
    activeItems = result?.items || [];
  } else activeItems = [];
  render(activeItems, settings.autoSend);
  $("heading").textContent = "Detected media";
  $("subtitle").textContent = "Media links in this tab only";
  $("clear").textContent = "Clear this tab's list";
  $("bridge").textContent = "Checking the local StreamWelder bridge…";
  try {
    const response = await fetch("http://127.0.0.1:18473/health", { method: "GET" });
    $("bridge").textContent = response.ok
      ? "StreamWelder bridge online"
      : `StreamWelder responded, but the bridge is not ready (HTTP ${response.status})`;
    $("bridge").className = response.ok ? "bridge online" : "bridge offline";
  } catch {
    $("bridge").textContent = "StreamWelder is not running or the local bridge is unavailable";
    $("bridge").className = "bridge offline";
  }
}

$("enabled").addEventListener("change", async event => {
  await chrome.storage.local.set({ enabled: event.target.checked });
});
$("autoSend").addEventListener("change", async event => {
  await chrome.storage.local.set({ autoSend: event.target.checked });
  await refresh();
});
$("items").addEventListener("click", async event => {
  const button = event.target.closest("button[data-send-url]");
  if (!button || activeTabId === null) return;
  button.disabled = true;
  button.textContent = "Sending…";
  try {
    const result = await chrome.runtime.sendMessage({
      action: "sendToStreamWelder", url: button.dataset.sendUrl, tabId: activeTabId
    });
    if (!result?.ok) throw new Error(result?.error || "Handoff failed");
    await refresh();
  } catch (error) {
    button.disabled = false;
    button.textContent = "Retry";
    button.title = error.message;
  }
});
$("clear").addEventListener("click", async () => {
  if (activeTabId === null) return;
  const { detected = [] } = await chrome.storage.local.get({ detected: [] });
  await chrome.storage.local.set({ detected: detected.filter(item => item.tabId !== activeTabId) });
  await refresh();
});
chrome.storage.onChanged.addListener(() => { void refresh(); });
refresh();
