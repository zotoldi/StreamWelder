"use strict";
const BRIDGE_URL="http://127.0.0.1:18473";
const BRIDGE_KEY="56e27ddf197a950fc86787bc38b663ac76d6864f941a38cf";
const seen=new Map();
const pendingAutoSend=new Set();
function classify(value){try{const u=new URL(value),p=u.pathname.toLowerCase();if(/\.mp4$/.test(p))return"MP4";if(/\.webm$/.test(p)||/^video\d+\.videa\.hu$/i.test(u.hostname))return"WEBM";if(/\.m3u8$/.test(p)||/m3u8/i.test(p))return"M3U8";}catch{}return null;}
async function getItems(tabId){const{detected=[]}=await chrome.storage.local.get({detected:[]});return detected.filter(x=>x.tabId===tabId);}
async function updateTab(tabId){try{await chrome.tabs.sendMessage(tabId,{action:"mediaUpdated",items:await getItems(tabId)});}catch{}}
async function sendToApp(item,manual=false){const payload={...item,manual};const r=await fetch(BRIDGE_URL+(item.type==="MP4"?"/video":"/m3u8"),{method:"POST",headers:{"Content-Type":"application/json; charset=utf-8","X-StreamWelder-Key":BRIDGE_KEY},body:JSON.stringify(payload)});if(!r.ok)throw Error("Bridge returned HTTP "+r.status);}
async function markSent(tabId,url){const{detected=[]}=await chrome.storage.local.get({detected:[]});await chrome.storage.local.set({detected:detected.map(x=>x.tabId===tabId&&x.url===url?{...x,sent:true}:x)});await updateTab(tabId);}
async function sendStored(url,tabId){const item=(await getItems(tabId)).find(x=>x.url===url);if(!item)throw Error("Link not found in this tab.");if(item.sent)throw Error("This link was already sent. Reload the page to enable sending it again.");await sendToApp(item,true);await markSent(tabId,url);}
chrome.runtime.onMessage.addListener((m,s,reply)=>{const tabId=s.tab?.id??m.tabId;if(m?.action==="clearTabMedia"){if(!Number.isInteger(tabId)){reply({ok:false,error:"Could not identify source tab."});return;}chrome.storage.local.get({detected:[]}).then(({detected})=>chrome.storage.local.set({detected:detected.filter(x=>x.tabId!==tabId)})).then(()=>{reply({ok:true});void updateTab(tabId);}).catch(e=>reply({ok:false,error:e.message}));return true;}if(m?.action==="getTabMedia"){if(!Number.isInteger(tabId)){reply({ok:false,items:[]});return;}getItems(tabId).then(items=>reply({ok:true,items})).catch(e=>reply({ok:false,error:e.message,items:[]}));return true;}if(m?.action==="sendToStreamWelder"&&typeof m.url==="string"){if(!Number.isInteger(tabId)){reply({ok:false,error:"Could not identify source tab."});return;}sendStored(m.url,tabId).then(()=>reply({ok:true})).catch(e=>reply({ok:false,error:e.message}));return true;}});
async function detect(d){if(d.tabId<0||!d.url||d.url.startsWith(BRIDGE_URL))return;const cfg=await chrome.storage.local.get({enabled:true,autoSend:false});if(!cfg.enabled)return;const type=classify(d.url);if(!type)return;const now=Date.now(),key=d.tabId+"|"+d.url,prev=seen.get(key);if(prev&&now-prev<1200)return;seen.set(key,now);let tab;try{tab=await chrome.tabs.get(d.tabId);}catch{return;}const item={tabId:d.tabId,url:d.url,title:tab.title||"",type,referer:d.documentUrl||d.initiator||"",origin:d.initiator||"",userAgent:"",detectedAt:now,sent:false};const{detected=[]}=await chrome.storage.local.get({detected:[]});const old=detected.find(x=>x.tabId===d.tabId&&x.url===d.url);
if(old){
  await updateTab(d.tabId);
  if(cfg.autoSend&&!old.sent){
    const sendKey=d.tabId+"|"+d.url;
    if(pendingAutoSend.has(sendKey))return;
    pendingAutoSend.add(sendKey);
    try{await sendToApp(old,false);await markSent(d.tabId,d.url);}
    catch(e){console.debug("StreamWelder bridge unavailable:",e.message);}
    finally{pendingAutoSend.delete(sendKey);}
  }
  return;
}
const next=[...detected,item];
await chrome.storage.local.set({detected:next.slice(-1000)});
await updateTab(d.tabId);
if(cfg.autoSend){
  const sendKey=d.tabId+"|"+d.url;
  if(pendingAutoSend.has(sendKey))return;
  pendingAutoSend.add(sendKey);
  try{await sendToApp(item,false);await markSent(d.tabId,d.url);}
  catch(e){console.debug("StreamWelder bridge unavailable:",e.message);}
  finally{pendingAutoSend.delete(sendKey);}
}}
chrome.webRequest.onBeforeRequest.addListener(d=>{void detect(d);},{urls:["<all_urls>"]});
chrome.tabs.onUpdated.addListener((tabId,change)=>{if(change.status==="loading"){for(const k of seen.keys())if(k.startsWith(tabId+"|"))seen.delete(k);chrome.storage.local.get({detected:[]}).then(({detected})=>chrome.storage.local.set({detected:detected.map(x=>x.tabId===tabId?{...x,sent:false}:x)})).then(()=>updateTab(tabId));}});
chrome.tabs.onRemoved.addListener(tabId=>{chrome.storage.local.get({detected:[]}).then(({detected})=>chrome.storage.local.set({detected:detected.filter(x=>x.tabId!==tabId)}));for(const k of seen.keys())if(k.startsWith(tabId+"|"))seen.delete(k);});
chrome.runtime.onInstalled.addListener(()=>chrome.storage.local.get({enabled:true,autoSend:false,detected:[]}).then(x=>chrome.storage.local.set(x)));
