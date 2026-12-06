"use strict";

const BRIDGE_URL = "http://127.0.0.1:18473";
const BRIDGE_KEY = "56e27ddf197a950fc86787bc38b663ac76d6864f941a38cf";
const MAX_ITEMS_PER_TAB = 100;
const seen = new Map();

function classify(url) {
  try {
    const parsed = new URL(url);
    const path = parsed.pathname.toLowerCase();
    if (/\.mp4$/.test(path)) return "MP4";
    if (/\.webm$/.test(path) || /^video\d+\.videa\.hu$/i.test(parsed.hostname)) return "WEBM";
    if (/\.m3u8$/.test(path) || /m3u8/i.test(path)) return "M3U8";
  } catch { /* Ignore malformed URLs. */ }
  return null;
}

async function getItems(tabId) {
  const { detected = [] } = await chrome.storage.local.get({ detected: [] });
  return detected.filter(item => item.tabId === tabId);
}

async function updateTab(tabId) {
  try {
    await chrome.tabs.sendMessage(tabId, { action: "mediaUpdated", items: await getItems(tabId) });
  } catch { /* No content script in this tab (e.g. restricted browser page). */ }
}

async function storeItem(item) {
  const { detected = [], enabled = true } = await chrome.storage.local.get(["detected", "enabled"]);
  if (!enabled || detected.some(entry => entry.tabId === item.tabId && entry.url === item.url)) return;
  const tabItems = detected.filter(entry => entry.tabId === item.tabId);
  const keep = detected.filter(entry => entry.tabId !== item.tabId);
  await chrome.storage.local.set({ detected: [...keep, item, ...tabItems].slice(0, 1000) });
  await updateTab(item.tabId);
}

async function sendToApp(item) {
  const endpoint = item.type === "MP4" ? "/video" : "/m3u8";
  const response = await fetch(BRIDGE_URL + endpoint, {
    method: "POST",
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "X-StreamWelder-Key": BRIDGE_KEY
    },
    body: JSON.stringify(item)
  });
  if (!response.ok) throw new Error("Bridge returned HTTP " + response.status);
}

async function sendStoredItem(url, tabId) {
  const items = await getItems(tabId);
  const item = items.find(entry => entry.url === url);
  if (!item) throw new Error("This media link is not in the active tab's list.");
  if (item.sent) return;
  await sendToApp(item);
  const { detected = [] } = await chrome.storage.local.get({ detected: [] });
  await chrome.storage.local.set({
    detected: detected.map(entry => entry.tabId === tabId && entry.url === url ? { ...entry, sent: true } : entry)
  });
  await updateTab(tabId);
}

chrome.runtime.onMessage.addListener((message, sender, sendResponse) => {
  if (message?.action === "getTabMedia") {
    const tabId = sender.tab?.id ?? message.tabId;
    if (!Number.isInteger(tabId)) { sendResponse({ ok: false, items: [] }); return; }
    getItems(tabId).then(items => sendResponse({ ok: true, items }))
      .catch(error => sendResponse({ ok: false, error: error.message, items: [] }));
    return true;
  }
  if (message?.action === "sendToStreamWelder" && typeof message.url === "string") {
    const tabId = sender.tab?.id ?? message.tabId;
    if (!Number.isInteger(tabId)) { sendResponse({ ok: false, error: "Could not identify the source tab." }); return; }
    sendStoredItem(message.url, tabId)
      .then(() => sendResponse({ ok: true }))
      .catch(error => sendResponse({ ok: false, error: error.message }));
    return true;
  }
});

async function handleRequest(details) {
  if (details.tabId < 0 || !details.url || details.url.startsWith(BRIDGE_URL)) return;
  const settings = await chrome.storage.local.get({ enabled: true, autoSend: true });
  if (!settings.enabled) return;
  const type = classify(details.url);
  if (!type) return;

  const now = Date.now();
  const key = details.tabId + "|" + details.url;
  const previous = seen.get(key);
  if (previous && now - previous < 15000) return;
  seen.set(key, now);
  if (seen.size > 1000) {
    for (const [entry, time] of seen) if (now - time > 60000) seen.delete(entry);
  }

  const item = {
    tabId: details.tabId,
    url: details.url,
    title: "",
    type,
    referer: details.documentUrl || details.initiator || "",
    origin: details.initiator || "",
    userAgent: "",
    detectedAt: now,
    sent: false
  };

  try {
    const tab = await chrome.tabs.get(details.tabId);
    item.title = tab.title || "";
  } catch { /* The tab may have closed. */ }

  await storeItem(item);
  if (settings.autoSend) {
    try {
      await sendToApp(item);
      const { detected = [] } = await chrome.storage.local.get({ detected: [] });
      await chrome.storage.local.set({
        detected: detected.map(entry => entry.tabId === item.tabId && entry.url === item.url ? { ...entry, sent: true } : entry)
      });
      await updateTab(item.tabId);
    } catch (error) {
      console.debug("StreamWelder bridge is unavailable:", error.message);
    }
  }
}

chrome.webRequest.onBeforeRequest.addListener(details => {
  void handleRequest(details);
}, { urls: ["<all_urls>"] });

chrome.tabs.onRemoved.addListener(tabId => {
  chrome.storage.local.get({ detected: [] }).then(({ detected }) => {
    chrome.storage.local.set({ detected: detected.filter(item => item.tabId !== tabId) });
  });
  for (const key of seen.keys()) if (key.startsWith(tabId + "|")) seen.delete(key);
});

chrome.runtime.onInstalled.addListener(() => {
  chrome.storage.local.get({ enabled: true, autoSend: true, detected: [] }).then(settings => {
    chrome.storage.local.set(settings);
  });
});
