// Run against the Journal with an isolated database and a fresh browser context.
async page => {
  const base = new URL(page.url()).origin;
  const check = (ok, message) => { if (!ok) throw new Error(message); };
  const editor = page.locator('form[action="/articles"]');
  const title = page.locator('#editor-title');
  await page.goto(base + '/register');
  const csrf = await page.locator('input[name="_csrf"]').first().inputValue();
  const post = (path, fields, headers = {}) => page.request.post(base + path, {
    data: new URLSearchParams(fields).toString(),
    headers: {'Content-Type': 'application/x-www-form-urlencoded', Accept: 'text/html', ...headers},
    maxRedirects: 0,
  });
  const register = await post('/register', {_csrf: csrf, username: 'formreader', email: 'forms@example.test'});
  check(register.status() === 422 && (await register.text()).includes('data-bwf-error-for="password"'), 'Missing password error');
  const valid = await post('/register', {_csrf: csrf, username: 'formreader', email: 'forms@example.test', password: 'a-valid-test-password'});
  check(valid.status() === 303, 'Registration');
  await page.goto(base + '/articles/new');
  const token = await editor.locator('input[name="_csrf"]').inputValue();
  const fields = {_csrf: token, title: 'a', description: 'Kept description', body: 'Kept body'};
  const limit = '😀'.repeat(199) + 'a';
  await title.fill(limit);
  check(await title.evaluate(e => e.validity.valid && Array.from(e.value).length === 200), 'Unicode boundary in editor');
  await title.fill(limit + 'a');
  check(await title.evaluate(e => !e.validity.valid), 'Unicode overflow in editor');
  const submissions = await page.evaluate(() => {
    const form = document.createElement('form');
    const external = document.createElement('input');
    const button = document.createElement('button');
    form.id = 'external-test';
    form.dataset.bwfFields = JSON.stringify({q: {type: 'string', present: true, maxLength: 2}});
    form.dataset.bwfClosed = '';
    external.setAttribute('form', form.id);
    external.name = 'q';
    external.value = '😀a';
    external.readOnly = true;
    form.append(button);
    document.body.append(form, external);
    let submitted = 0;
    form.addEventListener('submit', event => { event.preventDefault(); submitted++; });
    function allowed() {
      const before = submitted;
      form.requestSubmit(button);
      return submitted > before;
    }
    const result = [allowed()];
    external.value += 'a';
    result.push(allowed());
    external.value = 'a';
    external.disabled = true;
    result.push(allowed());
    external.disabled = false;
    button.name = 'q';
    result.push(allowed());
    button.name = 'typo';
    result.push(allowed());
    button.removeAttribute('name');
    result.push(allowed());
    form.remove();
    external.remove();
    return result.join(',');
  });
  check(submissions === 'true,false,false,false,false,true', 'External controls, Unicode, disabled controls and submitters');
  for (const [value, extra, fragment] of [[limit + 'a', {}, false], ['  ', {'HX-Request': 'true'}, true]]) {
    const invalid = await post('/articles', {...fields, title: value}, extra);
    const html = await invalid.text();
    check(invalid.status() === 422 && html.includes('data-bwf-error-for="title"') && html.includes(fields.description), 'Article field error and preserved values');
    check(fragment ? html.startsWith('<form') : html.startsWith('<!doctype html>'), 'Document or fragment');
  }
  await title.fill('  ');
  await page.locator('#editor-description').fill(fields.description);
  await page.locator('#editor-body').fill(fields.body);
  const response = page.waitForResponse(r => r.url() === base + '/articles' && r.request().method() === 'POST');
  await editor.getByRole('button', {name:'Save article'}).click();
  const boosted = await response;
  check(boosted.status() === 422 && boosted.request().headers()['hx-request'] === 'true', 'HTMX browser submission');
  await editor.locator('[data-bwf-error-for="title"]').waitFor();
  check(await title.getAttribute('aria-invalid') === 'true' && await page.locator('#editor-body').inputValue() === fields.body, 'Inline error after HTMX swap');
  const multiple = await post('/articles', [['_csrf',token],['title','a'],['title','b'],['body','ok']]);
  const invalidHtml = await multiple.text();
  check(multiple.status() === 422 && ['title','description'].every(k => invalidHtml.includes('data-bwf-error-for="' + k + '"')), 'All malformed fields reported');
  const created = await post('/articles', {...fields, title: limit});
  check(created.status() === 303, 'Server accepts 200 Unicode code points');
  const edit = created.headers().location.replace('/article/','/editor/');
  const invalidEdit = await post(edit, {...fields, title: limit + 'a'}, {'HX-Request':'true'});
  check(invalidEdit.status() === 422 && (await invalidEdit.text()).startsWith('<form'), 'Edit fragment');
  const saved = await post(edit, {...fields, title:'Updated'});
  check(saved.status() === 303, 'Valid edit');
  const jsonError = await post('/articles', {...fields, title: '  '}, {Accept:'application/json'});
  check(jsonError.status() === 422 && jsonError.headers()['content-type'].startsWith('application/json'), 'JSON negotiation');
  check((await jsonError.json()).some(issue => issue.field === 'title' && issue.message), 'JSON field error');
  const mixedCase = await post('/articles', {...fields, title:' '}, {'Content-Type':'Application/X-Www-Form-Urlencoded; charset=UTF-8'});
  check(mixedCase.status() === 422, 'Case-insensitive form content type');
  const wrongType = await post('/articles', fields, {'Content-Type':'application/x-www-form-urlencoded-invalid'});
  check(wrongType.status() === 400, 'Reject other form content types');
  const auth = await post('/articles', {...fields, _csrf: ''});
  check(auth.status() === 403, 'CSRF precedes form validation');
  return 'PASS Journal contract errors, create and edit, HTML/HTMX/JSON, Unicode and CSRF';
}
