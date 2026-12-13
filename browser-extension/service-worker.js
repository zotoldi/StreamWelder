"use strict";
const seen=new Map();
const pendingAutoSend=new Set();
const tabEpoch=new Map();
const navigationUrls=new Map();

function classify(value){try{const u=new URL(value),p=u.pathname.toLowerCase();if(/\.mp4$/.test(p))return"MP4";if(/\.webm$/.test(p)||/^video\d+\.videa\.hu$/i.test(u.hostname))return"WEBM";if(/\.m3u8$/.test(p)||/m3u8/i.test(p))return"M3U8";}catch{}return null;}
async function getItems(tabId){const{detected=[]}=await chrome.storage.local.get({detected:[]});return detected.filter(x=>x.tabId===tabId);}
async function updateTab(tabId){try{await chrome.tabs.sendMessage(tabId,{action:"mediaUpdated",items:await getItems(tabId)});}catch{}}
async function resetTabMedia(tabId){
  tabEpoch.set(tabId,(tabEpoch.get(tabId)||0)+1);
  for(const key of seen.keys())if(key.startsWith(tabId+"|"))seen.delete(key);
  const{detected=[]}=await chrome.storage.local.get({detected:[]});
  await chrome.storage.local.set({detected:detected.filter(x=>x.tabId!==tabId)});
  await updateTab(tabId);
}
async function sendToApp(item,manual=false){
  const payload={...item,manual};
  await new Promise((resolve,reject)=>{
    let settled=false;
    let port;
    const finish=(error)=>{
      if(settled)return;
      settled=true;
      clearTimeout(timeout);
      try{port?.disconnect();}catch{}
      if(error)reject(error);else resolve();
    };
    const timeout=setTimeout(()=>finish(new Error("StreamWelder did not respond in time.")),20000);
    try{port=chrome.runtime.connectNative("com.streamwelder.bridge");}
    catch(error){finish(error);return;}
    port.onMessage.addListener(response=>{
      if(response?.ok)finish();
      else finish(new Error(response?.error||"StreamWelder rejected the media link."));
    });
    port.onDisconnect.addListener(()=>{
      const error=chrome.runtime.lastError;
      finish(new Error(error?.message||"Native Messaging host disconnected."));
    });
    port.postMessage(payload);
  });
}
async function markSent(tabId,url){const{detected=[]}=await chrome.storage.local.get({detected:[]});await chrome.storage.local.set({detected:detected.map(x=>x.tabId===tabId&&x.url===url?{...x,sent:true}:x)});await updateTab(tabId);}
async function sendStored(url,tabId){const item=(await getItems(tabId)).find(x=>x.url===url);if(!item)throw Error("Link not found in this tab.");if(item.sent)throw Error("This link was already sent. Reload the page to enable sending it again.");await sendToApp(item,true);await markSent(tabId,url);}

chrome.runtime.onMessage.addListener((m,s,reply)=>{
  const tabId=s.tab?.id??m.tabId;
  if(m?.action==="clearTabMedia"){
    if(!Number.isInteger(tabId)){reply({ok:false,error:"Could not identify source tab."});return;}
    resetTabMedia(tabId).then(()=>reply({ok:true})).catch(e=>reply({ok:false,error:e.message}));
    return true;
  }
  if(m?.action==="spaNavigation"&&typeof m.url==="string"){
    if(!Number.isInteger(tabId)){reply({ok:false,error:"Could not identify source tab."});return;}
    handleHistoryNavigation(tabId,m.url).then(()=>reply({ok:true})).catch(e=>reply({ok:false,error:e.message}));
    return true;
  }
  if(m?.action==="getTabMedia"){
    if(!Number.isInteger(tabId)){reply({ok:false,items:[]});return;}
    getItems(tabId).then(items=>reply({ok:true,items})).catch(e=>reply({ok:false,error:e.message,items:[]}));
    return true;
  }
  if(m?.action==="sendToStreamWelder"&&typeof m.url==="string"){
    if(!Number.isInteger(tabId)){reply({ok:false,error:"Could not identify source tab."});return;}
    sendStored(m.url,tabId).then(()=>reply({ok:true})).catch(e=>reply({ok:false,error:e.message}));
    return true;
  }
});

async function detect(d){
  if(d.tabId<0||!d.url||d.url.startsWith(BRIDGE_URL))return;
  const epoch=tabEpoch.get(d.tabId)||0;
  const cfg=await chrome.storage.local.get({enabled:true,autoSend:false});
  if(!cfg.enabled||(tabEpoch.get(d.tabId)||0)!==epoch)return;
  const type=classify(d.url);
  if(!type)return;
  const now=Date.now(),key=d.tabId+"|"+d.url,prev=seen.get(key);
  if(prev&&now-prev<1200)return;
  seen.set(key,now);
  let tab;
  try{tab=await chrome.tabs.get(d.tabId);}catch{return;}
  if((tabEpoch.get(d.tabId)||0)!==epoch)return;
  const item={tabId:d.tabId,url:d.url,title:tab.title||"",type,referer:d.documentUrl||d.initiator||"",origin:d.initiator||"",userAgent:"",detectedAt:now,sent:false};
  const{detected=[]}=await chrome.storage.local.get({detected:[]});
  if((tabEpoch.get(d.tabId)||0)!==epoch)return;
  const old=detected.find(x=>x.tabId===d.tabId&&x.url===d.url);
  if(old){
    await updateTab(d.tabId);
    if(cfg.autoSend&&!old.sent){
      const sendKey=d.tabId+"|"+d.url;
      if(pendingAutoSend.has(sendKey))return;
      pendingAutoSend.add(sendKey);
      try{if((tabEpoch.get(d.tabId)||0)===epoch){await sendToApp(old,false);if((tabEpoch.get(d.tabId)||0)===epoch)await markSent(d.tabId,d.url);}}
      catch(e){console.debug("StreamWelder bridge unavailable:",e.message);}
      finally{pendingAutoSend.delete(sendKey);}
    }
    return;
  }
  if((tabEpoch.get(d.tabId)||0)!==epoch)return;
  await chrome.storage.local.set({detected:[...detected,item].slice(-1000)});
  await updateTab(d.tabId);
  if(cfg.autoSend){
    const sendKey=d.tabId+"|"+d.url;
    if(pendingAutoSend.has(sendKey))return;
    pendingAutoSend.add(sendKey);
    try{if((tabEpoch.get(d.tabId)||0)===epoch){await sendToApp(item,false);if((tabEpoch.get(d.tabId)||0)===epoch)await markSent(d.tabId,d.url);}}
    catch(e){console.debug("StreamWelder bridge unavailable:",e.message);}
    finally{pendingAutoSend.delete(sendKey);}
  }
}

chrome.webRequest.onBeforeRequest.addListener(d=>{void detect(d);},{urls:["<all_urls>"]});

// A committed main-frame navigation starts a fresh page-scoped media list.
// History API navigations cover SPA sites that change the address without
// loading a new document. Fragment-only changes are intentionally ignored.
chrome.webNavigation.onCommitted.addListener(details=>{
  if(details.frameId!==0)return;
  navigationUrls.set(details.tabId,details.url);
  void resetTabMedia(details.tabId);
});
async function handleHistoryNavigation(tabId,url){
  if(typeof url!=="string")return;
  if(navigationUrls.get(tabId)===url)return;
  navigationUrls.set(tabId,url);
  await resetTabMedia(tabId);
}
chrome.webNavigation.onHistoryStateUpdated.addListener(details=>{
  if(details.frameId!==0)return;
  void handleHistoryNavigation(details.tabId,details.url);
});

chrome.tabs.onUpdated.addListener((tabId,change,tab)=>{
  if(change.status==="loading"){
    for(const k of seen.keys())if(k.startsWith(tabId+"|"))seen.delete(k);
    chrome.storage.local.get({detected:[]}).then(({detected})=>chrome.storage.local.set({detected:detected.map(x=>x.tabId===tabId?{...x,sent:false}:x)})).then(()=>updateTab(tabId));
  }
  if(typeof tab.url==="string"&&!navigationUrls.has(tabId))navigationUrls.set(tabId,tab.url);
});
chrome.tabs.onRemoved.addListener(tabId=>{
  chrome.storage.local.get({detected:[]}).then(({detected})=>chrome.storage.local.set({detected:detected.filter(x=>x.tabId!==tabId)}));
  for(const k of seen.keys())if(k.startsWith(tabId+"|"))seen.delete(k);
  tabEpoch.delete(tabId);
  navigationUrls.delete(tabId);
});
chrome.runtime.onInstalled.addListener(()=>chrome.storage.local.get({enabled:true,autoSend:false,detected:[]}).then(x=>chrome.storage.local.set(x)));
