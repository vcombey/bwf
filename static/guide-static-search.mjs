export function initializeStaticSearch(root) {
  const query = new URLSearchParams(location.search).get('q') ?? '';

  for (const region of root.querySelectorAll('[data-static-search]')) {
    const entries = Array.from(region.querySelectorAll('[data-search-text]'), element => ({
      element,
      text: element.dataset.searchText.toLowerCase(),
    }));
    const empty = region.querySelector('[data-search-empty]');
    const count = region.querySelector('[data-search-count]');
    const input = region.querySelector('input[name="q"]');
    const search = input ?? document.querySelector('.mast input[name="q"]');

    function filter(value) {
      const term = value.trim().toLowerCase();
      let matches = 0;
      for (const { element, text } of entries) {
        element.hidden = !text.includes(term);
        if (!element.hidden) matches++;
      }
      empty.hidden = matches !== 0;
      if (count) count.textContent = matches + (matches === 1 ? ' chapter' : ' chapters');
    }

    if (search) search.value = query;
    filter(query);
    input?.addEventListener('input', () => filter(input.value));
  }
}

initializeStaticSearch(document);
