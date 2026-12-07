(() => {
"use strict";
if (window.__streamWelderHistoryHook) return;
window.__streamWelderHistoryHook = true;

let lastUrl = location.href;
function notifyIfRouteChanged() {
  const previous = new URL(lastUrl);
  const current = new URL(location.href);
  previous.hash = "";
  current.hash = "";
  const changed = previous.href !== current.href;
  lastUrl = location.href;
  if (changed) {
    window.dispatchEvent(new CustomEvent("__streamwelder_spa_navigation", {
      detail: location.href
    }));
  }
}

for (const method of ["pushState", "replaceState"]) {
  const original = history[method];
  history[method] = function (...args) {
    const result = Reflect.apply(original, this, args);
    notifyIfRouteChanged();
    return result;
  };
}

window.addEventListener("popstate", notifyIfRouteChanged);
})();