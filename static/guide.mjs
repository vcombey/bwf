import { highlightExamples } from './guide-syntax.mjs';
import { initializeStaticSearch } from './guide-static-search.mjs';
import { mountLanding } from './singularity/landing.mjs';

function mountGuide(signal) {
  // The search form can wrap onto a second line on narrow screens.
  const mast = document.querySelector('.mast');
  if (mast) {
    const syncMastHeight = () => document.documentElement.style.setProperty('--mast-height', mast.offsetHeight + 'px');
    syncMastHeight();
    const observer = new ResizeObserver(syncMastHeight);
    observer.observe(mast);
    signal.addEventListener('abort', () => observer.disconnect(), {once: true});
  }

  const menu = document.querySelector('.library details');
  const narrow = matchMedia('(max-width: 48rem)');
  function sizeMenu() {
    if (menu) menu.open = !narrow.matches;
  }
  sizeMenu();
  narrow.addEventListener('change', sizeMenu, {signal});

  const language = document.querySelector('.guide-language');
  if (language) {
    function preserveSection() {
      language.hash = window.location.hash;
    }
    preserveSection();
    window.addEventListener('hashchange', preserveSection, {signal});
    // Boosted links capture their initial href. Use the chapter and anchor now displayed.
    language.addEventListener('htmx:configRequest', ({detail}) => {
      detail.path = language.pathname + language.search + language.hash;
    }, {signal});
  }

  const guidePage = document.querySelector('#guide-page');
  const chapterLinks = document.querySelectorAll('.library a[href]');
  const search = mast?.querySelector('input[name="q"]');
  // Resolve the site root from the asset URL to keep the static export's base path.
  const guideRoot = new URL('../', import.meta.url);
  const french = document.documentElement.lang === 'fr';

  function updateChapterSelection() {
    const path = location.pathname.replace(/\/$/, '');
    for (const link of chapterLinks) {
      const active = link.pathname.replace(/\/$/, '') === path;
      link.setAttribute('aria-current', active ? 'page' : 'false');
    }
  }

  function updateGuidePage() {
    if (!guidePage) return;
    highlightExamples(guidePage);
    updateChapterSelection();
    if (language) {
      const localeRoot = new URL(french ? 'fr/' : '', guideRoot);
      const alternateRoot = new URL(french ? '' : 'fr/', guideRoot);
      const path = location.pathname.slice(localeRoot.pathname.length);
      language.href = new URL(path + location.search + location.hash, alternateRoot).href;
    }
    if (search && search.value === search.defaultValue) {
      search.defaultValue = new URLSearchParams(location.search).get('q') ?? '';
      search.value = search.defaultValue;
    }
    initializeStaticSearch(guidePage);
  }

  updateGuidePage();
  document.addEventListener('htmx:afterSwap', event => {
    if (event.target === guidePage && event.detail.xhr) updateGuidePage();
  }, {signal});
}

let current;
function mountPage() {
  current?.abort();
  current = new AbortController();
  const preview = document.querySelector('body > #swagger-ui');
  document.documentElement.classList.remove('embedded');
  if (preview) {
    import('./singularity/swagger-preview.js').then(module => module.mountPreview(preview));
  } else if (document.querySelector('.site-header')) {
    initializeStaticSearch(document);
    mountLanding(current.signal);
  } else {
    mountGuide(current.signal);
  }
}

mountPage();
document.addEventListener('htmx:afterSwap', ({detail}) => {
  if (detail.target === document.body) mountPage();
});
document.addEventListener('htmx:historyRestore', mountPage);
