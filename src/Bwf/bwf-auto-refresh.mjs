import morphdom from './morphdom.mjs';

const scopes = new Map();
const requests = new Set();
let suspended = false;

function localUrl(value) {
  let url;
  try { url = new URL(value, location.href); } catch { return null; }
  if (url.origin !== location.origin || !/^https?:$/.test(url.protocol)) return null;
  url.hash = '';
  return url.href;
}

function editing(el) {
  if (el instanceof HTMLInputElement) {
    if (el.type === 'hidden') return false;
    if (el.type === 'file') return true;
    return el === document.activeElement || el.value !== el.defaultValue || el.checked !== el.defaultChecked;
  }
  if (el instanceof HTMLTextAreaElement) return el === document.activeElement || el.value !== el.defaultValue;
  if (el instanceof HTMLSelectElement) {
    if (el === document.activeElement) return true;
    const options = Array.from(el.options);
    if (el.multiple) return options.some(o => o.selected !== o.defaultSelected);
    let initial = options.map(o => o.defaultSelected).lastIndexOf(true);
    if (initial < 0 && el.size <= 1) initial = options.findIndex(o => !o.matches(':disabled'));
    return el.selectedIndex !== initial;
  }
  return el.isContentEditable && el.contains(document.activeElement);
}

function patch(scope, html) {
  const {target, kind} = scope;
  let next;
  if (kind === 'page') {
    const doc = new DOMParser().parseFromString(html, 'text/html');
    document.title = doc.title;
    scope.snapshot = doc.querySelector('meta[name="bwf-auto-refresh"]')?.dataset.bwfSnapshot;
    next = doc.body;
  } else {
    const template = document.createElement('template');
    template.innerHTML = html;
    if (kind === 'outer') {
      next = template.content.getElementById(target.id);
      if (!next) throw new Error('Auto Refresh response is missing target ' + target.id);
    } else {
      next = target.cloneNode(false);
      next.append(template.content);
    }
  }
  next.querySelectorAll('script').forEach(node => node.remove());
  morphdom(target, next, {
    onBeforeElUpdated(from, to) {
      if (editing(from) || from.isEqualNode(to)) return false;
      // A nested subscription owns its rendered content while its source is stable.
      const nested = scopes.get(from);
      if (from !== target && nested?.kind === 'outer' && from.dataset.bwfRefreshUrl === to.dataset.bwfRefreshUrl &&
          from.dataset.bwfRefresh === to.dataset.bwfRefresh) return false;
      return true;
    },
    onBeforeElChildrenUpdated(from, to) {
      const nested = scopes.get(from);
      if (from === target || nested?.kind !== 'inner') return true;
      const marker = to.querySelector(':scope > meta[name="bwf-refresh-contents"]');
      return !marker || localUrl(marker.dataset.bwfRefreshUrl) !== nested.url;
    },
  });
  window.htmx?.process(target);
  target.dispatchEvent(new CustomEvent('bwf:refresh', {bubbles: true}));
  scan();
}

function disconnect(scope) {
  clearTimeout(scope.timer);
  scope.timer = null;
  const socket = scope.socket;
  scope.socket = null;
  if (socket) socket.close();
}

function connect(scope) {
  if (scope.socket || scope.timer || requests.size || suspended || !scope.target.isConnected) return;
  const address = new URL(scope.url);
  address.protocol = address.protocol === 'https:' ? 'wss:' : 'ws:';
  const id = scope.kind === 'page' ? '' : scope.target.id;
  const target = encodeURIComponent(id).replace(/[!'()*.]/g, c => '%' + c.charCodeAt(0).toString(16));
  const protocol = ['bwf1', scope.kind, scope.snapshot || '-', target].join('.');
  const socket = new WebSocket(address.href, protocol);
  scope.socket = socket;
  socket.onopen = () => { scope.delay = 0; };
  socket.onmessage = ({data}) => {
    if (scope.socket !== socket || requests.size || !scope.target.isConnected) return;
    if (scope.kind === 'page' && localUrl(location.href) !== scope.url) return;
    try { patch(scope, data); }
    catch (error) {
      scope.target.dispatchEvent(new CustomEvent('bwf:refresh-error', {bubbles: true, detail: error}));
      scope.snapshot = '';
      socket.close();
    }
  };
  socket.onclose = ({code}) => {
    if (scope.socket !== socket) return;
    scope.socket = null;
    if (code === 4401) { location.reload(); return; }
    if (code === 4404) {
      if (scope.kind === 'page') location.reload();
      else {
        scope.target.removeAttribute('data-bwf-refresh');
        scope.target.replaceChildren();
        scan();
      }
      return;
    }
    scope.delay = Math.min(15000, (scope.delay || 250) * 2);
    scope.timer = setTimeout(() => { scope.timer = null; connect(scope); }, scope.delay);
  };
}

const markerSelector = 'meta[name="bwf-auto-refresh"], [data-bwf-refresh], meta[name="bwf-refresh-contents"]';

function scan() {
  const seen = new Set();
  for (const marker of document.querySelectorAll(markerSelector)) {
    if (marker.closest('[hx-disable], [data-hx-disable]')) continue;
    const page = marker.matches('meta[name="bwf-auto-refresh"]');
    const inner = marker.matches('meta[name="bwf-refresh-contents"]');
    const kind = page ? 'page' : inner ? 'inner' : 'outer';
    const target = page ? document.body : inner ? marker.parentElement : marker;
    if (!target || (!page && (!target.id || document.getElementById(target.id) !== target))) continue;
    const source = page ? location.href : marker.dataset.bwfRefreshUrl;
    const url = source && localUrl(source);
    if (!url) continue;
    seen.add(target);
    let scope = scopes.get(target);
    if (!scope || scope.kind !== kind || scope.url !== url) {
      if (scope) disconnect(scope);
      scope = {target, kind, url};
      scopes.set(target, scope);
    }
    if (scope.marker !== marker || scope.markedHash !== marker.dataset.bwfSnapshot) {
      scope.marker = marker;
      scope.snapshot = scope.markedHash = marker.dataset.bwfSnapshot;
    }
    connect(scope);
  }
  for (const [target, scope] of scopes) {
    if (!seen.has(target)) { disconnect(scope); scopes.delete(target); }
  }
}

// A successful mutation may replace only a child of a live scope. Reconcile the
// authoritative render after the swap; a frame from the prior connection is stale.
document.addEventListener('htmx:beforeSend', ({detail: {xhr}}) => {
  requests.add(xhr);
  for (const scope of scopes.values()) {
    scope.snapshot = '';
    disconnect(scope);
  }
  xhr.addEventListener('loadend', () => { requests.delete(xhr); scan(); }, {once: true});
});

new MutationObserver(records => {
  const containsMarker = node => node.nodeType === 1 && (node.matches(markerSelector) || node.querySelector(markerSelector));
  if (records.some(r => [...r.addedNodes, ...r.removedNodes].some(containsMarker))) scan();
}).observe(document.body, {childList: true, subtree: true});
for (const event of ['htmx:afterSwap', 'htmx:historyRestore']) document.addEventListener(event, scan);
window.addEventListener('pagehide', () => { suspended = true; scopes.forEach(disconnect); });
window.addEventListener('pageshow', () => { suspended = false; scan(); });
scan();
