"use strict";

const BRIDGE_URL = "http://127.0.0.1:18473";
const BRIDGE_KEY = "56e27ddf197a950fc86787bc38b663ac76d6864f941a38cf";
const MAX_ITEMS = 100;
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

async function remember(item) {
  const { detected = [], enabled = true } = await chrome.storage.local.get(["detected", "enabled"]);
  if (!enabled || detected.some(entry => entry.url === item.url)) return;
  const next = [item, ...detected].slice(0, MAX_ITEMS);
  await chrome.storage.local.set({ detected: next });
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

async function handleRequest(details) {
  if (details.tabId < 0 || !details.url || details.url.startsWith(BRIDGE_URL)) return;
  const settings = await chrome.storage.local.get({ enabled: true });
  if (!settings.enabled) return;
  const type = classify(details.url);
  if (!type) return;

  const now = Date.now();
  const previous = seen.get(details.url);
  if (previous && now - previous < 15000) return;
  seen.set(details.url, now);
  if (seen.size > 500) {
    for (const [url, time] of seen) if (now - time > 60000) seen.delete(url);
  }

  const item = {
    url: details.url,
    title: "",
    type,
    referer: details.documentUrl || details.initiator || "",
    origin: details.initiator || "",
    userAgent: ""
  };

  try {
    const tab = await chrome.tabs.get(details.tabId);
    item.title = tab.title || "";
  } catch { /* The tab may have closed. */ }

  await remember({ ...item, detectedAt: now, sent: false });
  try {
    await sendToApp(item);
    const { detected = [] } = await chrome.storage.local.get("detected");
    await chrome.storage.local.set({
      detected: detected.map(entry => entry.url === item.url ? { ...entry, sent: true } : entry)
    });
  } catch (error) {
    console.debug("StreamWelder bridge is unavailable:", error.message);
  }
}

chrome.webRequest.onBeforeRequest.addListener(details => {
  void handleRequest(details);
}, { urls: ["<all_urls>"] });

chrome.runtime.onInstalled.addListener(() => {
  chrome.storage.local.get({ enabled: true, detected: [] }).then(settings => {
    chrome.storage.local.set(settings);
  });
});
