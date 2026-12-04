import { highlightExamples } from './guide-syntax.mjs';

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
