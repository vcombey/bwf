import morphdom from './morphdom.mjs';

const textInputTypes = new Set(['text', 'search', 'email', 'tel', 'url', 'password']);
const validityAttributes = ['aria-invalid', 'aria-describedby', 'data-bwf-invalid', 'data-bwf-original-invalid'];

// Inspect the browser's successful controls, including external owners and the submitter.
function contractIssue(form, submitter) {
  const rules = JSON.parse(form.dataset.bwfFields);
  const fields = new FormData(form, submitter);
  for (const [name, rule] of Object.entries(rules)) {
    const values = fields.getAll(name);
    if (rule.present && !values.length) return [name, `Missing ${name}.`];
    if (rule.type !== 'array' && values.length > 1) return [name, `Supply one value for ${name}.`];
    const spec = rule.type === 'array' ? rule.items : rule;
    for (const value of values) {
      if (typeof value !== 'string') return [name, 'This form accepts text values.'];
      if (spec?.type === 'string') {
        const length = Array.from(value).length;
        if (length > spec.maxLength) return [name, `Use at most ${spec.maxLength} characters.`];
        if (length < spec.minLength) return [name, `Use at least ${spec.minLength} characters.`];
      }
      if (spec?.type === 'boolean' && value !== 'true' && value !== 'false') return [name, 'Choose true or false.'];
      if (['boolean', 'string'].includes(spec?.type) && spec.enum && !spec.enum.some(option => String(option) === value)) return [name, 'Choose a listed value.'];
    }
  }
  if (form.hasAttribute('data-bwf-closed')) {
    for (const name of fields.keys()) {
      if (name !== '_csrf' && !Object.hasOwn(rules, name)) return [name, `Unknown form field ${name}.`];
    }
  }
}

function reportContractIssue(form, [name, message]) {
  const control = Array.from(form.elements).find(field => field.name === name && field.willValidate);
  if (control && !control.validity.customError) {
    control.setCustomValidity(message);
    control.reportValidity();
    control.setCustomValidity('');
  } else {
    const alert = document.createElement('p');
    alert.setAttribute('role', 'alert');
    alert.setAttribute('data-bwf-contract-error', '');
    alert.textContent = message;
    form.append(alert);
  }
}

document.addEventListener('submit', event => {
  const form = event.target;
  if (!(form instanceof HTMLFormElement) || !form.hasAttribute('data-bwf-fields')) return;
  form.querySelector(':scope > [data-bwf-contract-error]')?.remove();
  if (['formaction', 'formmethod', 'formenctype'].some(attr => event.submitter?.hasAttribute(attr))) {
    event.preventDefault();
    event.stopImmediatePropagation();
    reportContractIssue(form, ['', 'This button changes the destination of a contract form.']);
    return;
  }
  if (form.noValidate || event.submitter?.formNoValidate) return;
  const issue = contractIssue(form, event.submitter ?? undefined);
  if (issue) {
    event.preventDefault();
    event.stopImmediatePropagation();
    reportContractIssue(form, issue);
  }
}, true);

function responseMediaType(xhr) {
  return xhr.getResponseHeader('Content-Type')?.split(';', 1)[0].trim().toLowerCase();
}

function clearSubmittedField(form, formData) {
  const name = form.getAttribute('data-bwf-clear-on-204');
  if (!name) return;

  const field = form.elements.namedItem(name);
  const textField = field instanceof HTMLTextAreaElement ||
    (field instanceof HTMLInputElement && textInputTypes.has(field.type));
  if (!textField || field.name !== name) return;

  const submitted = formData.getAll(name);
  if (submitted.length === 1 && field.value === submitted[0]) field.value = '';
}

function showFormError(trigger, xhr) {
  const id = trigger.getAttribute('data-bwf-form-error');
  if (!id) return;
  const template = document.getElementById(id);
  if (!(template instanceof HTMLTemplateElement) || !template.content.firstElementChild) return;

  const alert = template.content.firstElementChild.cloneNode(true);
  if (responseMediaType(xhr) === 'text/plain' && xhr.responseText.trim()) alert.textContent = xhr.responseText;
  alert.setAttribute('data-bwf-form-alert', '');
  trigger.append(alert);
}

function syncValidity(from, to) {
  for (const attr of validityAttributes) {
    if (to.hasAttribute(attr)) from.setAttribute(attr, to.getAttribute(attr));
    else from.removeAttribute(attr);
  }
}

function clearFieldError(form, error) {
  for (const control of form.querySelectorAll('[data-bwf-invalid]')) {
    if (control.dataset.bwfInvalid !== error.id) continue;
    const help = (control.getAttribute('aria-describedby') || '').split(/\s+/).filter(id => id && id !== error.id);
    if (help.length) control.setAttribute('aria-describedby', help.join(' '));
    else control.removeAttribute('aria-describedby');
    if (control.dataset.bwfOriginalInvalid) control.setAttribute('aria-invalid', control.dataset.bwfOriginalInvalid);
    else control.removeAttribute('aria-invalid');
    delete control.dataset.bwfInvalid;
    delete control.dataset.bwfOriginalInvalid;
  }
  if (error.hasAttribute('data-bwf-field-error')) {
    error.replaceChildren();
    error.hidden = true;
    error.removeAttribute('role');
    error.removeAttribute('id');
    delete error.dataset.bwfErrorFor;
  } else error.remove();
}

function discardStaleErrors(incoming, submitted, current) {
  for (const error of incoming.querySelectorAll('[data-bwf-error-for]')) {
    const previous = submitted.getAll(error.dataset.bwfErrorFor);
    const now = current.getAll(error.dataset.bwfErrorFor);
    if (previous.length !== now.length || !previous.every((value, i) => value === now[i])) clearFieldError(incoming, error);
  }
}

function swapValidationForm(detail) {
  const {requestConfig, xhr} = detail;
  const form = requestConfig.elt;
  if (xhr.status !== 422 || !(form instanceof HTMLFormElement) || !form.isConnected || responseMediaType(xhr) !== 'text/html') return;
  const template = document.createElement('template');
  template.innerHTML = detail.serverResponse;
  const incoming = template.content.firstElementChild;
  if (!(incoming instanceof HTMLFormElement) || !incoming.hasAttribute('data-bwf-invalid-form') ||
      incoming.getAttribute('action') !== form.getAttribute('action')) return;

  requestConfig.bwfValidationHandled = true;
  detail.shouldSwap = false;
  incoming.querySelectorAll('script').forEach(script => script.remove());
  discardStaleErrors(incoming, requestConfig.formData, new FormData(form));
  morphdom(form, incoming, {
    onBeforeElUpdated(from, to) {
      // Keep the live controls and their selection, including secrets the server never echoes.
      if (!from.matches('input:not([type="hidden"]), textarea, select')) return true;
      syncValidity(from, to);
      return false;
    },
  });
  window.htmx.process(form);
}

document.addEventListener('htmx:beforeSwap', ({ detail }) => {
  swapValidationForm(detail);
  const { boosted, requestConfig, target, xhr } = detail;
  if (!boosted || requestConfig.verb !== 'get' || target !== document.body || !detail.isError) return;
  const mediaType = responseMediaType(xhr);
  if (mediaType === 'text/plain') {
    const message = document.createElement('pre');
    message.textContent = xhr.responseText;
    detail.serverResponse = message.outerHTML;
  }
  if (mediaType === 'text/html' || mediaType === 'text/plain') detail.shouldSwap = true;
});

document.addEventListener('htmx:configRequest', ({ detail }) => {
  if (!['post', 'put', 'patch', 'delete'].includes(detail.verb.toLowerCase())) return;
  let url;
  try {
    url = new URL(detail.path, document.baseURI);
  } catch {
    return;
  }
  if (url.origin !== window.location.origin) return;

  const token = document.querySelector('meta[name="bwf-csrf"]')?.content;
  if (token) detail.headers['X-CSRF-Token'] = token;
});

document.addEventListener('htmx:beforeRequest', ({ detail: { elt } }) => {
  if (elt.matches('form[data-bwf-invalid-form]')) {
    for (const error of elt.querySelectorAll('[data-bwf-error-for]')) clearFieldError(elt, error);
    elt.removeAttribute('data-bwf-invalid-form');
  }
  if (elt.matches('[data-bwf-form-error]')) {
    elt.querySelector(':scope > [data-bwf-form-alert]')?.remove();
  }
});

document.addEventListener('htmx:afterRequest', ({ detail: { requestConfig, xhr } }) => {
  const trigger = requestConfig.elt;
  if (!trigger.isConnected) return;
  if (xhr.status === 204 && trigger instanceof HTMLFormElement) clearSubmittedField(trigger, requestConfig.formData);
  else if (!requestConfig.bwfValidationHandled && (xhr.status === 0 || xhr.status >= 400)) showFormError(trigger, xhr);
});
