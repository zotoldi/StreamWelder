(() => {
  "use strict";
  if (window.__streamWelderFloatingGrabber) return;
  window.__streamWelderFloatingGrabber = true;

  const host = document.createElement("div");
  host.id = "streamwelder-floating-grabber";
  const shadow = host.attachShadow({ mode: "closed" });
  shadow.innerHTML = `
    <style>
      :host { all: initial; }
      .fab { position:fixed; right:22px; bottom:22px; z-index:2147483647; width:58px; height:58px;
        border:0; border-radius:50%; padding:0; display:none; align-items:center; justify-content:center;
        background:linear-gradient(135deg,#df347c,#8c62c7); color:#fff; font:900 19px "Segoe UI",Arial,sans-serif;
        letter-spacing:-1px; box-shadow:0 5px 22px #0007; cursor:grab; touch-action:none; user-select:none; }
      .fab.dragging { cursor:grabbing; opacity:.9; }
      .count { position:absolute; right:-3px; top:-4px; min-width:20px; height:20px; padding:0 4px;
        border:2px solid #fff; border-radius:12px; background:#24212d; color:#fff;
        display:flex; align-items:center; justify-content:center; font:700 10px Arial; letter-spacing:0; }
      .panel { position:fixed; right:22px; bottom:92px; z-index:2147483647; width:min(360px,calc(100vw - 32px));
        max-height:55vh; overflow:auto; display:none; padding:10px; border:1px solid #51445f; border-radius:14px;
        background:#1d1928; color:#f5f1fb; box-shadow:0 8px 32px #0009; font:13px/1.4 "Segoe UI",Arial,sans-serif; }
      .head { display:flex; align-items:center; justify-content:space-between; padding:5px 4px 11px; font-weight:800; }
      .close { border:0; background:transparent; color:#fff; font-size:22px; cursor:pointer; }
      .entry { display:flex; align-items:center; gap:8px; width:100%; margin:5px 0; padding:9px;
        border:1px solid #393147; border-radius:9px; background:#292337; color:#fff; text-align:left; }
      .kind { flex:none; padding:4px 5px; border-radius:5px; background:#49304a; color:#ff9ac6; font-size:9px; font-weight:800; }
      .info { min-width:0; flex:1; }
      .info b,.info small { display:block; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }
      .info b { font-size:11px; } .info small { color:#a69bb7; font-size:10px; }
      .send { flex:none; padding:5px 7px; border:1px solid #70446b; border-radius:6px; background:#39283f; color:#ffb1d0; cursor:pointer; }
      .sent { color:#83d6a5; font-size:10px; }
      .empty { padding:18px 5px; color:#a69bb7; text-align:center; }
      .hint { padding:8px 4px 2px; color:#8e829f; font-size:10px; }
    </style>
    <button class="fab" title="StreamWelder Link Grabber" aria-label="Open detected media">SW<span class="count">0</span></button>
    <section class="panel" aria-label="Detected media">
      <div class="head"><span>Detected media on this tab</span><button class="close" aria-label="Close">×</button></div>
      <div class="list"></div><div class="hint">Only links detected in this tab are shown.</div>
    </section>`;
  (document.documentElement || document).appendChild(host);
  const fab=shadow.querySelector(".fab"), panel=shadow.querySelector(".panel"), list=shadow.querySelector(".list");
  let items=[];
  let autoSend=true;
  let drag=null;
  let suppressClick=false;

  function render() {
    fab.querySelector(".count").textContent=items.length>99?"99+":String(items.length);
    fab.style.display=items.length?"flex":"none";
    list.replaceChildren();
    if (!items.length) { const empty=document.createElement("div"); empty.className="empty"; empty.textContent="No media links detected on this tab."; list.append(empty); return; }
    for (const item of items) {
      const row=document.createElement("div"); row.className="entry";
      const kind=document.createElement("span"); kind.className="kind"; kind.textContent=item.type;
      const info=document.createElement("span"); info.className="info";
      const title=document.createElement("b"); title.textContent=item.title || (()=>{try{return new URL(item.url).hostname}catch{return item.url}})();
      const url=document.createElement("small"); url.textContent=item.url; info.append(title,url);
      row.append(kind,info);
      if (item.sent) { const sent=document.createElement("span"); sent.className="sent"; sent.textContent="✓"; row.append(sent); }
      else if (!autoSend) { const send=document.createElement("button"); send.className="send"; send.textContent="Send";
        send.addEventListener("click", async e=>{e.stopPropagation();send.disabled=true;send.textContent="…";
          const result=await chrome.runtime.sendMessage({action:"sendToStreamWelder",url:item.url});
          if(!result?.ok){send.disabled=false;send.textContent="Retry";send.title=result?.error||"Send failed";}
        }); row.append(send); }
      list.append(row);
    }
  }
  async function sync() {
    const [result,settings]=await Promise.all([
      chrome.runtime.sendMessage({action:"getTabMedia"}),
      chrome.storage.local.get({autoSend:true,enabled:true})
    ]);
    items=result?.items||[]; autoSend=settings.autoSend; host.style.display=settings.enabled?"":"none"; render();
  }
  fab.addEventListener("click",()=>{if(suppressClick){suppressClick=false;return;}panel.style.display=panel.style.display==="block"?"none":"block";});
  shadow.querySelector(".close").addEventListener("click",()=>panel.style.display="none");
  fab.addEventListener("pointerdown",e=>{
    if(e.button!==0)return; const r=fab.getBoundingClientRect();
    drag={id:e.pointerId,x:e.clientX,y:e.clientY,left:r.left,top:r.top,moved:false}; fab.setPointerCapture(e.pointerId); e.preventDefault();
  });
  fab.addEventListener("pointermove",e=>{
    if(!drag||drag.id!==e.pointerId)return; const dx=e.clientX-drag.x,dy=e.clientY-drag.y;
    if(!drag.moved&&Math.hypot(dx,dy)<5)return;
    drag.moved=true;fab.classList.add("dragging");
    fab.style.left=Math.max(0,Math.min(innerWidth-fab.offsetWidth,drag.left+dx))+"px";
    fab.style.top=Math.max(0,Math.min(innerHeight-fab.offsetHeight,drag.top+dy))+"px";
    fab.style.right="auto";fab.style.bottom="auto";
  });
  const endDrag=e=>{if(!drag||e.pointerId!==undefined&&drag.id!==e.pointerId)return;
    if(drag.moved){suppressClick=true;setTimeout(()=>suppressClick=false,250);}
    drag=null;fab.classList.remove("dragging");};
  fab.addEventListener("pointerup",endDrag);fab.addEventListener("pointercancel",endDrag);
  chrome.runtime.onMessage.addListener(message=>{
    if(message?.action==="mediaUpdated"){items=message.items||[];render();}
  });
  chrome.storage.onChanged.addListener(changes=>{
    if(changes.enabled||changes.autoSend)void sync();
  });
  void sync();
})();