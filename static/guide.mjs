import { highlightExamples } from './guide-syntax.mjs';
import { initializeStaticSearch } from './guide-static-search.mjs';

highlightExamples(document);

// The search form can wrap onto a second line on narrow screens.
const mast = document.querySelector('.mast');
if (mast) {
  const syncMastHeight = () => document.documentElement.style.setProperty('--mast-height', mast.offsetHeight + 'px');
  syncMastHeight();
  new ResizeObserver(syncMastHeight).observe(mast);
}

const menu = document.querySelector('.library details');
const narrow = matchMedia('(max-width: 48rem)');
function sizeMenu() {
  if (menu) menu.open = !narrow.matches;
}
sizeMenu();
narrow.addEventListener('change', sizeMenu);

const language = document.querySelector('.guide-language');
if (language) {
  function preserveSection() {
    language.hash = window.location.hash;
  }
  preserveSection();
  window.addEventListener('hashchange', preserveSection);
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
  if (search) search.value = new URLSearchParams(location.search).get('q') ?? '';
  initializeStaticSearch(guidePage);
}

updateChapterSelection();
document.addEventListener('htmx:afterSettle', event => {
  if (event.target === guidePage && event.detail.xhr) updateGuidePage();
});
document.addEventListener('htmx:historyRestore', updateGuidePage);
