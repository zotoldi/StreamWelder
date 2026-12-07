"use strict";
const $=id=>document.getElementById(id);
let activeTabId=null, language="en";
const t=(key,vars)=>window.StreamWelderI18n.t(language,key,vars);
function applyLanguage(){
  document.documentElement.lang=language;
  $("language").value=language;
  $("languageLabel").textContent=t("language");
  $("detectedLabel").textContent=t("detected");
  $("tabOnlyLabel").textContent=t("tabOnly");
  $("floatingLabel").textContent=t("floating");
  $("floatingDesc").textContent=t("floatingDesc");
  $("automaticLabel").textContent=t("automatic");
  $("clear").textContent=t("clearTab");
  $("empty").textContent=t("empty");
  $("modeDescription").textContent=$("autoSend").checked?t("autoOn"):t("autoOff");
}
async function copyText(value){try{await navigator.clipboard.writeText(value);return true;}catch{const a=document.createElement("textarea");a.value=value;a.style.position="fixed";a.style.opacity="0";document.body.append(a);a.select();const ok=document.execCommand("copy");a.remove();return ok;}}
async function copyWithFeedback(button,value,label){const ok=await copyText(value);button.textContent=ok?t("copied"):t("tryAgain");button.title=ok?t("copiedTitle"):t("copyFailed");setTimeout(()=>{if(button.isConnected){button.textContent=label;button.title="";}},1200);}
function render(items){
  $("items").replaceChildren();$("empty").hidden=items.length>0;
  for(const item of items){
    const row=document.createElement("div");row.className="item";
    const type=document.createElement("span");type.className="type";type.textContent=item.type;
    const details=document.createElement("div");details.className="details";
    const title=document.createElement("strong");title.textContent=item.title||new URL(item.url).pathname.split("/").pop()||item.url;title.dataset.full=title.textContent;
    const url=document.createElement("small");url.textContent=item.url;url.dataset.full=item.url;details.append(title,url);row.append(type,details);
    const actions=document.createElement("div");actions.className="actions";
    const send=document.createElement("button");send.className="send";send.textContent=item.sent?t("sent"):t("send");send.disabled=!!item.sent;
    send.onclick=async()=>{send.disabled=true;const r=await chrome.runtime.sendMessage({action:"sendToStreamWelder",url:item.url,tabId:activeTabId});if(!r?.ok){send.disabled=false;send.title=r.error;}else await refresh();};
    const cn=document.createElement("button");cn.className="copy";cn.textContent=t("copyName");cn.title=title.textContent;cn.onclick=()=>copyWithFeedback(cn,title.textContent,t("copyName"));
    const cu=document.createElement("button");cu.className="copy";cu.textContent=t("copyUrl");cu.title=item.url;cu.onclick=()=>copyWithFeedback(cu,item.url,t("copyUrl"));
    actions.append(send,cn,cu);row.append(actions);$("items").append(row);
  }
}
async function refresh(){
  const[cfg,tabs]=await Promise.all([chrome.storage.local.get({enabled:true,autoSend:false,showFloatingGrabber:true,language:"en"}),chrome.tabs.query({active:true,currentWindow:true})]);
  language=cfg.language==="hu"?"hu":"en";activeTabId=tabs[0]?.id??null;
  $("enabled").checked=cfg.enabled;$("autoSend").checked=cfg.autoSend;$("floatingGrabber").checked=cfg.showFloatingGrabber;
  applyLanguage();
  const r=activeTabId===null?{items:[]}:await chrome.runtime.sendMessage({action:"getTabMedia",tabId:activeTabId});render(r?.items||[]);
  try{const h=await fetch("http://127.0.0.1:18473/health");$("bridge").textContent=h.ok?t("bridgeOnline"):t("bridgeNotReady",{status:h.status});$("bridge").className=h.ok?"bridge online":"bridge offline";}
  catch{$("bridge").textContent=t("appNotRunning");$("bridge").className="bridge offline";}
}
$("language").onchange=e=>chrome.storage.local.set({language:e.target.value});
$("enabled").onchange=e=>chrome.storage.local.set({enabled:e.target.checked});
$("autoSend").onchange=e=>{chrome.storage.local.set({autoSend:e.target.checked});$("modeDescription").textContent=e.target.checked?t("autoOn"):t("autoOff");};
$("floatingGrabber").onchange=e=>chrome.storage.local.set({showFloatingGrabber:e.target.checked});
$("clear").onclick=async()=>{if(activeTabId===null)return;await chrome.runtime.sendMessage({action:"clearTabMedia",tabId:activeTabId});refresh();};
chrome.storage.onChanged.addListener(()=>void refresh());
void refresh();