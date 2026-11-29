import { marked } from './marked.mjs';
import DOMPurify from './purify.mjs';

function renderMarkdown() {
  for (const article of document.querySelectorAll('[data-markdown="true"].whitespace-pre-wrap')) {
    const markdown = marked.parse(article.textContent);
    article.replaceChildren(DOMPurify.sanitize(markdown, {
      RETURN_DOM_FRAGMENT: true,
      USE_PROFILES: { html: true },
      FORBID_TAGS: ['form', 'input', 'button', 'iframe', 'style'],
      FORBID_ATTR: ['style'],
    }));
    article.classList.remove('whitespace-pre-wrap');
  }
}

renderMarkdown();
document.addEventListener('bwf:refresh', renderMarkdown);
document.addEventListener('htmx:load', renderMarkdown);

const liveWrites = new WeakMap();

document.addEventListener('htmx:beforeRequest', ({ detail: { elt, xhr } }) => {
  if (!elt.matches('form[data-journal-live-write]')) return;
  const draft = elt.querySelector('textarea[name="body"]');
  elt.querySelector('[role="alert"]')?.remove();
  liveWrites.set(xhr, { form: elt, draft, submitted: draft?.value });
});

document.addEventListener('htmx:afterRequest', ({ detail: { xhr } }) => {
  const write = liveWrites.get(xhr);
  if (!write) return;
  liveWrites.delete(xhr);
  const { form, draft, submitted } = write;
  if (xhr.status === 204) {
    if (draft && draft.value === submitted) draft.value = '';
  } else if (form.isConnected && (xhr.status >= 400 || xhr.status === 0)) {
    const error = document.createElement('section');
    error.className = 'alert';
    error.dataset.variant = 'destructive';
    error.setAttribute('role', 'alert');
    error.textContent = xhr.responseText || 'Request failed. Try again.';
    form.append(error);
  }
});
