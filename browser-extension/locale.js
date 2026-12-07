"use strict";
(() => {
const strings = {
  en: {
    detected:"Detected media", tabOnly:"Media links in this tab only", floating:"Floating Grabber", floatingDesc:"Show the floating button on web pages",
    automatic:"Automatic handoff", autoOn:"Automatic handoff is enabled", autoOff:"Manual handoff: use Send", language:"Language",
    bridgeChecking:"Checking StreamWelder…", bridgeOnline:"StreamWelder bridge online", bridgeNotReady:"Bridge not ready (HTTP {status})", appNotRunning:"StreamWelder is not running",
    empty:"No media links detected yet.", clearTab:"Clear this tab's list", sent:"Sent", send:"Send", copyName:"Copy name", copyUrl:"Copy URL",
    copied:"Copied!", tryAgain:"Try again", copiedTitle:"Copied to clipboard", copyFailed:"Copy failed",
    grabberTitle:"StreamWelder Link Grabber", panelTitle:"Detected media on this tab", clearList:"Clear list", close:"Close",
    noLinks:"No media links detected on this tab.", listCleared:"List cleared", couldNotClear:"Could not clear list"
  },
  hu: {
    detected:"Felismerett média", tabOnly:"Csak ezen a lapon található média-linkek", floating:"Lebegő Grabber", floatingDesc:"Lebegő gomb megjelenítése a weboldalakon",
    automatic:"Automatikus átadás", autoOn:"Az automatikus átadás engedélyezve", autoOff:"Kézi átadás: használd a Küldés gombot", language:"Nyelv",
    bridgeChecking:"StreamWelder ellenőrzése…", bridgeOnline:"StreamWelder-kapcsolat aktív", bridgeNotReady:"A Bridge nem érhető el (HTTP {status})", appNotRunning:"A StreamWelder nem fut",
    empty:"Még nincs felismert média-link.", clearTab:"A lap listájának törlése", sent:"Elküldve", send:"Küldés", copyName:"Név másolása", copyUrl:"URL másolása",
    copied:"Másolva!", tryAgain:"Újra", copiedTitle:"Vágólapra másolva", copyFailed:"A másolás nem sikerült",
    grabberTitle:"StreamWelder Link Grabber", panelTitle:"Ezen a lapon felismert média", clearList:"Lista törlése", close:"Bezárás",
    noLinks:"Ezen a lapon nincs felismert média-link.", listCleared:"Lista törölve", couldNotClear:"A lista törlése nem sikerült"
  }
};
window.StreamWelderI18n = {
  strings,
  t(lang,key,vars={}) {
    let value = (strings[lang] || strings.en)[key] || strings.en[key] || key;
    for (const [name,replacement] of Object.entries(vars)) value=value.replaceAll("{"+name+"}",String(replacement));
    return value;
  }
};
})();