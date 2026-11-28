import { marked } from './marked.mjs';
import DOMPurify from './purify.mjs';

for (const article of document.querySelectorAll('[data-markdown="true"]')) {
  const markdown = marked.parse(article.textContent);
  article.replaceChildren(DOMPurify.sanitize(markdown, {
    RETURN_DOM_FRAGMENT: true,
    USE_PROFILES: { html: true },
    FORBID_TAGS: ['form', 'input', 'button', 'iframe', 'style'],
    FORBID_ATTR: ['style'],
  }));
  article.classList.remove('whitespace-pre-wrap');
}
