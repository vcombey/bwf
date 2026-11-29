import morphdom from './morphdom.mjs';

const scopes = new Map();
const requests = new Set();
let stream;
let reconnect;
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
  });
  window.htmx?.process(target);
  target.dispatchEvent(new CustomEvent('bwf:refresh', {bubbles: true}));
  scan();
}

function schedule(scope, delay = 40) {
  scope.dirty = true;
  if (suspended || requests.size || scope.controller || scope.timer) return;
  scope.timer = setTimeout(() => {
    scope.timer = null;
    if (!requests.size && !suspended && scope.target.isConnected) refresh(scope);
  }, delay);
}

async function refresh(scope) {
  const controller = new AbortController();
  scope.controller = controller;
  scope.dirty = false;
  let retry = 0;
  try {
    const headers = scope.kind === 'page' ? {} : {'HX-Request': 'true', 'HX-Target': scope.target.id};
    const res = await fetch(scope.url, {headers, credentials: 'same-origin', mode: 'same-origin',
      cache: 'no-store', signal: controller.signal});
    const html = await res.text();
    if (controller.signal.aborted || !scope.target.isConnected || scopes.get(scope.target) !== scope) return;
    if (scope.kind === 'page' && localUrl(location.href) !== scope.url) return;
    const redirect = res.headers.get('HX-Redirect') || (res.redirected && res.url);
    if (redirect) {
      const url = localUrl(redirect);
      if (url) location.assign(url);
      return;
    }
    if ([401, 403, 404, 410].includes(res.status)) {
      if (scope.kind === 'page') location.reload();
      else {
        scope.target.replaceChildren();
        scope.target.removeAttribute('data-bwf-refresh');
        scan();
      }
      return;
    }
    if (!res.ok || !res.headers.get('Content-Type')?.startsWith('text/html')) {
      throw new Error('Auto Refresh GET returned ' + res.status);
    }
    if (scope.lastHtml !== html) patch(scope, html);
    scope.lastHtml = html;
    scope.backoff = 0;
  } catch (error) {
    if (!controller.signal.aborted) {
      retry = scope.backoff = Math.min(30000, (scope.backoff || 500) * 2);
      scope.target.dispatchEvent(new CustomEvent('bwf:refresh-error', {bubbles: true, detail: error}));
    }
  } finally {
    scope.controller = null;
    if (scopes.get(scope.target) === scope && (scope.dirty || retry)) schedule(scope, retry);
  }
}

function cancel(scope) {
  clearTimeout(scope.timer);
  scope.timer = null;
  scope.controller?.abort();
}

function disconnect() {
  clearTimeout(reconnect);
  stream?.close();
  stream = null;
}

function scan() {
  const seen = new Set();
  const markers = document.querySelectorAll(markerSelector);
  for (const marker of markers) {
    if (marker.closest('[hx-disable], [data-hx-disable]')) continue;
    const page = marker.matches('meta[name="bwf-auto-refresh"]');
    const inner = marker.matches('meta[name="bwf-refresh-contents"]');
    const kind = page ? 'page' : inner ? 'inner' : 'outer';
    const target = page ? document.body : inner ? marker.parentElement : marker;
    if (!target || (!page && (!target.id || document.getElementById(target.id) !== target))) continue;
    const source = page ? location.href : marker.dataset.bwfRefreshUrl;
    const topics = marker.getAttribute('content') || marker.dataset.bwfRefresh;
    if (!source || !topics) continue;
    const url = localUrl(source);
    if (!url) continue;
    seen.add(target);
    const old = scopes.get(target);
    if (old?.url === url && old.topics === topics && old.kind === kind) continue;
    if (old) cancel(old);
    const scope = {target, url, kind, topics};
    scopes.set(target, scope);
    // A write can commit between rendering this fragment and inserting it.
    if (stream?.readyState === EventSource.OPEN) schedule(scope);
  }
  for (const [target, scope] of scopes) {
    if (!seen.has(target)) {
      cancel(scope);
      scopes.delete(target);
    }
  }
  if (!scopes.size || suspended) return disconnect();
  if (stream) return;
  stream = new EventSource('/_bwf/auto-refresh');
  stream.addEventListener('sync', () => scopes.forEach(scope => schedule(scope)));
  stream.addEventListener('change', ({data}) => {
    scopes.forEach(scope => { if (scope.topics.split(/\s+/).includes(data)) schedule(scope); });
  });
  stream.onerror = () => {
    if (stream?.readyState === EventSource.CLOSED) {
      disconnect();
      reconnect = setTimeout(scan, 3000);
    }
  };
}

document.addEventListener('htmx:beforeSend', ({detail: {xhr}}) => {
  requests.add(xhr);
  for (const scope of scopes.values()) {
    scope.lastHtml = null;
    if (scope.controller) scope.dirty = true;
    cancel(scope);
  }
  xhr.addEventListener('loadend', () => {
    requests.delete(xhr);
    scan();
    for (const scope of scopes.values()) if (scope.dirty) schedule(scope);
  }, {once: true});
});
// A component can also be removed by application JS, outside an HTMX swap.
const markerSelector = 'meta[name="bwf-auto-refresh"], [data-bwf-refresh], meta[name="bwf-refresh-contents"]';
new MutationObserver(records => {
  const containsMarker = node => node.nodeType === 1 && (node.matches(markerSelector) || node.querySelector(markerSelector));
  if (records.some(r => [...r.addedNodes, ...r.removedNodes].some(containsMarker))) scan();
}).observe(document.body, {childList: true, subtree: true});
for (const event of ['htmx:afterSwap', 'htmx:historyRestore']) document.addEventListener(event, scan);
window.addEventListener('pagehide', () => {
  suspended = true;
  scopes.forEach(cancel);
  disconnect();
});
window.addEventListener('pageshow', () => { suspended = false; scan(); });
scan();
