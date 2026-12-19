// Run against the Journal with an isolated database and a fresh browser context.
async page => {
  const base = new URL(page.url()).origin;
  const check = (ok, message) => { if (!ok) throw new Error(message); };
  const editor = page.locator('form[action="/articles"]');
  const title = page.locator('#editor-title');
  await page.goto(base + '/login');
  check(await page.locator('form[action="/login"]').evaluate(form => {
    const {email, password} = form.elements;
    return email.required && email.pattern === '[\\s\\S]{1,254}' &&
      password.required && password.type === 'password' && password.value === '';
  }), 'Login constraints from OpenAPI');
  const checkPreview = async (control, field, value, message) => {
    const response = page.waitForResponse(r => r.request().headers()['bwf-validate'] === field);
    await control.fill(value);
    await control.press('Tab');
    const reply = await response;
    const sent = new URLSearchParams(reply.request().postData());
    check(reply.status() === 200 && [...sent.keys()].join() === field && sent.get(field) === value,
      'Unexpected preview payload for ' + field);
    await page.locator('#' + field + '-feedback').getByText(message).waitFor();
    check(await control.getAttribute('aria-invalid') === 'true', 'Missing live error for ' + field);
  };
  await page.locator('#login-password').fill('keep-this-local');
  await checkPreview(page.locator('#login-email'), 'email', 'invalid', 'Enter a valid email address');
  check(await page.locator('#login-password').inputValue() === 'keep-this-local', 'Login preview cleared password');
  const login = page.locator('form[action="/login"]');
  const loginPreview = page.waitForResponse(r => r.request().headers()['bwf-validate'] === 'email');
  await login.locator('[name=email]').fill('unknown@example.test');
  await login.locator('[name=email]').press('Tab');
  await loginPreview;
  await login.locator('[data-bwf-error-for="email"]').waitFor({state:'detached'});
  const rejectedLogin = page.waitForResponse(r => r.url() === base + '/login' &&
    r.request().method() === 'POST' && !r.request().headers()['bwf-validate']);
  await login.locator('[name=password]').press('Enter');
  const loginResponse = await rejectedLogin;
  const loginHtml = await loginResponse.text();
  check(loginResponse.status() === 422 && loginHtml.startsWith('<form') &&
    !loginHtml.includes('keep-this-local'), 'Login rejection should return a safe form fragment');
  await login.getByRole('alert').filter({hasText:'Incorrect email or password.'}).waitFor();
  check(await login.evaluate(form => {
    const {email, password} = form.elements;
    const error = form.querySelector('[data-bwf-error-for="password"]');
    return error && password.getAttribute('aria-describedby')?.split(' ').includes(error.id) &&
      password.getAttribute('aria-invalid') === 'true' && !email.hasAttribute('aria-invalid') &&
      email.value === 'unknown@example.test' && password.value === 'keep-this-local' &&
      !form.querySelector('[data-bwf-form-alert]');
  }), 'Login should keep the local draft and associate one translated error with the password');
  const noScript = await page.context().browser().newContext({javaScriptEnabled: false, locale: 'fr-FR'});
  try {
    const visitor = await noScript.newPage();
    await visitor.goto(base + '/login');
    await visitor.locator('#login-email').fill('unknown@example.test');
    await visitor.locator('#login-password').fill('no-script-test');
    const [response] = await Promise.all([
      visitor.waitForResponse(r => r.url() === base + '/login' && r.request().method() === 'POST'),
      visitor.locator('#login-password').press('Enter'),
    ]);
    await visitor.getByRole('alert').filter({hasText:'Adresse e-mail ou mot de passe incorrect.'}).waitFor();
    check(response.status() === 422 && await visitor.locator('#login-email').inputValue() === 'unknown@example.test' &&
      await visitor.locator('#login-password').inputValue() === '' && !(await response.text()).includes('no-script-test'),
      'A plain login rejection should render a translated page without echoing the password');
  } finally { await noScript.close(); }
  await page.goto(base + '/register');
  const csrf = await page.locator('input[name="_csrf"]').first().inputValue();
  const post = (path, fields, headers = {}) => page.request.post(base + path, {
    data: new URLSearchParams(fields).toString(),
    headers: {'Content-Type': 'application/x-www-form-urlencoded', Accept: 'text/html', ...headers},
    maxRedirects: 0,
  });
  const account = {_csrf: csrf, username: 'formreader', email: 'forms@example.test', password: 'a-valid-test-password'};
  const preview = (selection, fields, headers = {}) =>
    post('/register', {_csrf: csrf, ...fields}, {'BWF-Validate': selection, ...headers});
  const username = page.locator('#registration-username');
  const password = page.locator('#registration-password');
  const feedback = page.locator('#username-feedback');
  check(await feedback.locator('ui-field-error').count() === 0,
    'BSX inserted an error before the view rendered one');
  check(await password.evaluate(e => e.required && e.pattern === '[\\s\\S]{8,256}'), 'OpenAPI password constraints');
  await password.fill(account.password);
  const pending = page.waitForRequest(req => req.headers()['bwf-validate'] === 'username');
  await username.fill('.');
  const params = new URLSearchParams((await pending).postData());
  check([...params.keys()].join() === 'username' && params.get('username') === '.', 'Preview leaked unrelated fields');
  await feedback.getByText('Enter a valid username').waitFor();
  check(await username.evaluate(el => document.activeElement === el && el.getAttribute('aria-invalid') === 'true' &&
    el.getAttribute('aria-describedby').split(' ').some(id => document.getElementById(id)?.dataset.bwfErrorFor === 'username')),
    'Live error must be associated with the focused input');
  check(await feedback.locator('ui-field-error[match="true"][data-bwf-error-for="username"] strong').isVisible(),
    'Expected a server error in the UI SDK field');
  await username.fill(account.username);
  await feedback.getByText('Username available').waitFor();
  check(await username.evaluate(el => el.getAttribute('aria-invalid') !== 'true' && !el.dataset.bwfInvalid),
    'Correction must clear the stale error');
  check(await feedback.count() === 1 && await page.locator('form[action="/register"]').count() === 1, 'hx-select nested a second form');
  await page.getByLabel('Email').fill('bad');
  await page.keyboard.press('Tab');
  await page.locator('#email-feedback').getByText('Enter a valid email address').waitFor();
  check(await password.inputValue() === account.password, 'Preview lost the password');

  // Change the input while the response is delayed, before the next debounced request.
  let resume;
  const gate = new Promise(resolve => { resume = resolve; });
  await page.route(base + '/register', async route => {
    await gate;
    await route.continue();
  }, {times: 1});
  const delayed = page.waitForRequest(req => req.headers()['bwf-validate'] === 'username');
  await username.fill('..');
  await delayed;
  await username.evaluate(el => { el.value = 'newer'; });
  const finished = page.waitForResponse(res => res.request().headers()['bwf-validate'] === 'username');
  resume();
  await (await finished).finished();
  await page.evaluate(() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve))));
  check(!(await feedback.innerText()).includes('Enter a valid username'), 'Stale preview overwrote newer input');

  // Exercise the same view with a group selector, leaving all controls intact.
  await page.evaluate(() => {
    const form = document.querySelector('form[action="/register"]');
    const target = document.createElement('div');
    target.id = 'identity-feedback';
    target.append(document.querySelector('#username-feedback'), document.querySelector('#email-feedback'));
    const button = document.createElement('button');
    button.type = 'button';
    button.textContent = 'Check both';
    button.setAttribute('hx-post', '/register');
    button.setAttribute('hx-headers', JSON.stringify({'BWF-Validate': 'username,email'}));
    button.setAttribute('hx-params', 'username,email');
    button.setAttribute('hx-target', '#identity-feedback');
    button.setAttribute('hx-select', '#username-feedback, #email-feedback');
    form.append(target, button);
    form.elements.username.value = '.';
    window.htmx.process(button);
  });
  const groupedRequest = page.waitForRequest(req => req.headers()['bwf-validate'] === 'username,email');
  await page.getByRole('button', {name: 'Check both'}).click();
  check(!new URLSearchParams((await groupedRequest).postData()).has('password'), 'Group sent the password');
  await page.locator('#identity-feedback #username-feedback').getByText('Enter a valid username').waitFor();
  await page.locator('#identity-feedback #email-feedback').getByText('Enter a valid email address').waitFor();
  check(await password.inputValue() === account.password, 'Group replaced the password input');
  await page.goto(base + '/register');
  const registration = page.locator('form[action="/register"]');
  await registration.evaluate(form => {
    form.noValidate = true;
    form.elements.username.value = '.';
    form.elements.email.value = 'forms@example.test';
    form.elements.password.value = 'short';
  });
  const rejected = page.waitForResponse(res => res.url() === base + '/register' && res.status() === 422);
  await page.getByRole('button', {name: 'Create account'}).click();
  await rejected;
  await feedback.getByText('Enter a valid username').waitFor();
  await registration.getByText('Use at least 8 characters').waitFor();
  check(await password.inputValue() === 'short', 'Final rejection cleared the live password');
  await username.fill(account.username);
  await feedback.getByText('Username available').waitFor();
  check(await registration.getByText('Use at least 8 characters').isVisible(), 'A correction removed an unrelated error');

  const group = await preview('username,email', {username: '.', email: '@@@'}, {'Accept-Language': 'fr'});
  const html = await group.text();
  check(group.status() === 200 && html.includes('nom valide') && html.includes('adresse électronique') &&
    html.trim().startsWith('<form') && html.includes('id="username-feedback"') &&
    !html.includes('data-bwf-error-for="password"'), 'Partial translated errors');
  for (const selection of ['', '* ,username', 'username,username', 'absent', 'username,']) {
    check((await preview(selection, {})).status() === 400, 'Invalid selection accepted ' + selection);
  }
  check((await preview('username', account)).status() === 400, 'Unexpected password was accepted');
  check((await post('/register', {username: 'a'}, {'BWF-Validate': 'username'})).status() === 403, 'Preview skipped CSRF');
  const invalid = await post('/register', {...account, username: '.', password: 'short'}, {'HX-Request': 'true'});
  const fragment = await invalid.text();
  check(invalid.status() === 422 && fragment.trim().startsWith('<form') && fragment.includes('Enter a valid username') &&
    fragment.includes('Use at least 8 characters') && !fragment.includes('short'), 'Rejected fragment');
  const duplicate = await post('/register', [...Object.entries(account), ['username', 'other']]);
  check(duplicate.status() === 422 && !(await duplicate.text()).includes(account.password), 'Repeated scalar or secret leak');
  const json = (data, headers = {}) => page.request.post(base + '/register', {
    data, headers: {Accept:'application/json', 'X-CSRF-Token':csrf, 'Accept-Language':'fr', ...headers}, maxRedirects:0
  });
  const short = await json({password:'abc'}, {'BWF-Validate':'password'});
  const report = await short.json();
  check(short.status() === 200 && report.valid === false && report.errors.length === 1 &&
    report.errors[0].field === 'password' && report.errors[0].code === 'too_short' &&
    report.errors[0].message.includes('8 caractères') && !JSON.stringify(report).includes('abc'), 'Localized JSON preview');
  const asHtml = await json({password:'abc'}, {'BWF-Validate':'password', Accept:'text/html'});
  check(asHtml.status() === 200 && (await asHtml.text()).includes(report.errors[0].message), 'JSON body with HTML response');
  const asJson = await preview('password', {password:'abc'}, {Accept:'application/json'});
  const issue = (await asJson.json()).errors[0];
  check(issue.code === report.errors[0].code && issue.message.includes('8 characters'), 'Stable key across locales and encodings');
  check((await json({username:'abc'}, {Accept:'image/png'})).status() === 406, 'Unacceptable response type');
  check((await json({username:'abc'}, {'Content-Type':'text/plain'})).status() === 415, 'Unsupported media type');
  const rejectedJson = await json({username:1, email:'bad', password:false});
  check(rejectedJson.status() === 422 && (await rejectedJson.json()).errors.length === 3, 'JSON rejection');
  check((await json({username:'a'}, {'X-CSRF-Token':'', 'BWF-Validate':'username'})).status() === 403, 'JSON CSRF');
  const { _csrf, ...data } = account;
  const verified = await json(data, {'BWF-Validate':'*'});
  check(verified.status() === 200 && (await verified.json()).valid === true, 'JSON preview');
  const all = await preview('*', account);
  check(all.status() === 200 && !(await all.text()).includes(account.password), 'Full preview ran the action');
  const register = await post('/register', {_csrf: csrf, username: 'formreader', email: 'forms@example.test'});
  check(register.status() === 422 && (await register.text()).includes('data-bwf-error-for="password"'), 'Missing password error');
  const fullPage = await register.text();
  check(fullPage.startsWith('<!doctype html>') && fullPage.includes('value="formreader"') &&
    fullPage.includes('aria-describedby="error-password"'), 'Classic rejection must reuse the page and connect the password error');
  const valid = await post('/register', {_csrf: csrf, username: 'formreader', email: 'forms@example.test', password: 'a-valid-test-password'});
  check(valid.status() === 303, 'Registration');
  // Sign-in rotates the session and its CSRF token.
  await page.goto(base + '/register');
  const fresh = await page.locator('input[name="_csrf"]').first().inputValue();
  const taken = await preview('username', {username: account.username, _csrf: fresh});
  check(taken.status() === 200 && (await taken.text()).includes('Username already taken'), 'Preview ignored database');
  const denial = await json({username: account.username}, {'BWF-Validate':'username','X-CSRF-Token':fresh});
  const business = (await denial.json()).errors[0];
  check(denial.status() === 200 && business.code === 'username_taken' && business.message === 'Ce nom est déjà utilisé',
    'JSON preview skipped translated business validation');
  const resubmit = await post('/register', {...account, _csrf: fresh, email: 'another@example.test'});
  check(resubmit.status() === 422 && (await resubmit.text()).includes('Username already taken'), 'Final action bypassed validate');
  const normalized = await preview('username', {_csrf: fresh, username: '  formreader  '});
  check((await normalized.text()).includes('Username already taken'), 'Preview ignored normalized username');
  const conflict = await post('/register', {...account, _csrf: fresh, username: 'another-reader', email: '  FORMS@EXAMPLE.TEST  '},
    {'HX-Request': 'true', 'Accept-Language': 'fr'});
  const conflictHtml = await conflict.text();
  check(conflict.status() === 422 && conflictHtml.includes('data-bwf-error-for="email"') &&
    conflictHtml.includes('déjà utilisée') && conflictHtml.includes('  FORMS@EXAMPLE.TEST  ') &&
    !conflictHtml.includes(account.password), 'Conflict must render the original safe values and translated error');
  await page.goto(base + '/settings');
  const settings = page.locator('form[action="/settings"]');
  const other = await page.context().browser().newContext();
  try {
    const signup = await other.newPage();
    await signup.goto(base + '/register');
    const otherToken = await signup.locator('input[name="_csrf"]').first().inputValue();
    const response = await other.request.post(base + '/register', {
      form: {_csrf: otherToken, username: 'otherreader', email: 'other@example.test', password: account.password},
      maxRedirects: 0,
    });
    check(response.status() === 303, 'Register another settings owner');
  } finally { await other.close(); }
  await checkPreview(settings.locator('[name=username]'), 'username', 'otherreader', 'Username already taken');
  await checkPreview(settings.locator('[name=email]'), 'email', 'OTHER@example.test', 'Email already in use');
  await settings.locator('[name=bio]').fill('Unsubmitted settings');
  const rejectedSettings = page.waitForResponse(r => r.url() === base + '/settings' &&
    r.request().method() === 'POST' && !r.request().headers()['bwf-validate']);
  await settings.getByRole('button', {name:'Save settings'}).click();
  check((await rejectedSettings).status() === 422, 'Settings conflicts must use field errors');
  await settings.locator('[data-bwf-error-for="email"]').waitFor();
  check(await settings.locator('[data-bwf-error-for="username"]').count() === 1 &&
    await settings.locator('[name=bio]').inputValue() === 'Unsubmitted settings', 'Keep both errors and the draft');
  await page.reload();
  check(await settings.locator('[name=username]').inputValue() === account.username &&
    await settings.locator('[name=email]').inputValue() === account.email &&
    await settings.locator('[name=bio]').inputValue() !== 'Unsubmitted settings', 'Conflict persisted a partial update');
  const replacement = settings.locator('[name=password]');
  check(await settings.evaluate(form => {
    const {username, email, bio, image, password} = form.elements;
    return username.required && username.pattern === '[\\s\\S]{1,64}' &&
      email.required && email.pattern === '[\\s\\S]{1,254}' &&
      !bio.required && bio.maxLength === 8000 && !image.required && image.pattern === '[\\s\\S]{0,2048}' &&
      !password.required && password.pattern === '[\\s\\S]{8,256}' && password.value === '' && password.validity.valid;
  }), 'OpenAPI settings controls');
  for (const [count, ok] of [[7,false],[8,true],[256,true],[257,false]]) {
    await replacement.fill('a'.repeat(count));
    check(await replacement.evaluate(el => el.validity.valid) === ok, 'Optional password length ' + count);
  }
  await replacement.fill('another-local-password');
  await checkPreview(settings.locator('[name=image]'), 'image', 'ftp://example.test/photo', 'Use an HTTP or HTTPS profile image URL');
  check(await replacement.inputValue() === 'another-local-password', 'Settings preview cleared password');
  const jsonBlank = await page.request.post(base + '/settings', {
    data: {password: ''}, headers: {'X-CSRF-Token':fresh, Accept:'application/json', 'BWF-Validate':'password'},
  });
  check(jsonBlank.status() === 200 && (await jsonBlank.json()).errors[0].code === 'too_short',
    'Only URL-encoded empty optional passwords mean unchanged');
  const settingsBody = {_csrf:fresh, username:account.username, email:account.email};
  for (const extra of [{username:'a'.repeat(65)}, {email:'a@' + 'b'.repeat(253)}, {bio:'a'.repeat(4001)},
    {image:'https://' + 'a'.repeat(2041)}, {password:'a'.repeat(257)}]) {
    const bad = await post('/settings', {...settingsBody,...extra});
    check(bad.status() === 422, 'Settings accepted oversized ' + Object.keys(extra)[0]);
  }
  await replacement.fill('');
  await settings.locator('[name=bio]').fill('  testing  ');
  await settings.locator('[name=image]').fill('https://example.test/me');
  const saving = page.waitForResponse(r => r.url() === base + '/settings' && r.request().method() === 'POST' && !r.request().headers()['bwf-validate']);
  await settings.getByRole('button', {name:'Save settings'}).click();
  const settingsResponse = await saving;
  check(settingsResponse.request().headers()['hx-boosted'] === 'true' && settingsResponse.status() === 200 &&
    settingsResponse.headers()['hx-location'] === '/profile/' + account.username,
    'Unexpected settings response ' + settingsResponse.status());
  await page.waitForURL(base + '/profile/' + account.username);
  await page.goto(base + '/settings');
  check(await settings.locator('[name=bio]').inputValue() === 'testing' &&
    await settings.locator('[name=image]').inputValue() === 'https://example.test/me', 'Settings normalization');
  await page.goto(base + '/editor');
  const token = await editor.locator('input[name="_csrf"]').inputValue();
  const fields = {_csrf: token, title: 'a', description: 'Kept description', body: 'Kept body'};
  check(await editor.evaluate(form => {
    const {title, description, body, tags} = form.elements;
    return title.required && title.pattern === '[\\s\\S]{1,200}' &&
      description.required && description.pattern === '[\\s\\S]{1,1000}' &&
      body.required && body.maxLength === 40000 && !tags.required && tags.pattern === '[\\s\\S]{0,1024}';
  }), 'Editor constraints from OpenAPI');
  const catalog = await page.request.post(base + '/mcp', {
    headers: {Accept:'application/json'},
    data: {jsonrpc:'2.0', id:1, method:'tools/list', params:{}}
  });
  const tools = (await catalog.json()).result.tools.map(tool => tool.name).sort();
  check(tools.join(',') === 'article,createArticle,searchArticles', 'Unexpected MCP tools ' + tools);
  const published = await page.request.post(base + '/mcp', {
    headers: {Accept:'application/json','X-CSRF-Token':token},
    data:{jsonrpc:'2.0',id:1,method:'tools/call',params:{name:'createArticle',arguments:{body:{
      title:'  MCP title  ',description:'  From MCP  ',body:'    Indented markdown  '}}}}
  });
  const reply = await published.json();
  check(published.ok() && reply.result?.structuredContent?.slug, 'MCP publish ' + published.status());
  const detail = await page.request.get(base + '/article/'+reply.result.structuredContent.slug,{headers:{Accept:'application/json'}});
  const savedArticle = await detail.json();
  check(savedArticle.body==='    Indented markdown  ' && savedArticle.title==='MCP title' && savedArticle.description==='From MCP','Normalization');
  console.log('PASS MCP publish, normalized text and preserved Markdown whitespace');
  const invalidTitle = await post('/articles', {_csrf: token, title: '   '},
    {'BWF-Validate':'title', Accept:'application/json', 'Accept-Language':'fr'});
  const feedbackJson = await invalidTitle.json();
  check(invalidTitle.status() === 200 && !feedbackJson.valid && feedbackJson.errors.length === 1 &&
    feedbackJson.errors[0].field === 'title' && feedbackJson.errors[0].message === 'Saisissez un titre',
    'Partial article validation with translated error');
  for (const [field, value] of [['description', ' '.repeat(2)], ['body', '  '],
    ['description', 'a'.repeat(1001)], ['body', 'a'.repeat(20001)], ['tags', 'a'.repeat(1025)]]) {
    const invalid = await post('/articles', {...fields, [field]:value}, {Accept:'application/json'});
    check(invalid.status() === 422 && (await invalid.json()).some(issue => issue.field === field && issue.code),
      'Article validation ignored ' + field);
  }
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
  const editPreview = await post(edit, {_csrf: token, description:' '}, {'BWF-Validate':'description'});
  const editHtml = await editPreview.text();
  check(editPreview.status() === 200 && editHtml.startsWith('<form') && editHtml.includes('action="' + edit + '"') &&
    editHtml.includes('data-bwf-error-for="description"') && !editHtml.includes('data-bwf-error-for="title"'),
    'Partial edit must retain the typed slug');
  check(editHtml.includes(fields.body), 'Partial preview restores the stored body for an untouched field');
  const cleared = await post(edit, {_csrf:token, body:''}, {'BWF-Validate':'body'});
  const clearedHtml = await cleared.text();
  check(cleared.status() === 200 && !clearedHtml.includes(fields.body) && clearedHtml.includes('data-bwf-error-for="body"'),
    'A cleared field must stay empty after validation');
  const saved = await post(edit, {...fields, title:'Updated'});
  check(saved.status() === 303, 'Valid edit');
  const article = created.headers().location;
  const comments = article + '/comments';
  const previewComment = await post(comments, {_csrf:token, body:'preview only'}, {'BWF-Validate':'body'});
  check(previewComment.status() === 200 && (await previewComment.text()).startsWith('<form'), 'Comment preview');
  const rejectedComment = await post(comments, {_csrf:token, body:'   '}, {'Accept-Language':'fr'});
  const rejectedPage = await rejectedComment.text();
  check(rejectedComment.status() === 422 && rejectedPage.startsWith('<!doctype html>') && !rejectedPage.includes('Updated') && rejectedPage.includes('Back to article') &&
    rejectedPage.includes('Écrivez un commentaire') && !rejectedPage.includes('preview only'), 'Comment page and preview isolation');
  const plain = await page.context().browser().newContext({
    javaScriptEnabled: false, locale: 'fr-FR', storageState: await page.context().storageState(),
  });
  try {
    const reader = await plain.newPage();
    await reader.goto(base + article);
    const link = reader.getByRole('link', {name:'Write a comment'});
    check(await link.getAttribute('href') === comments, 'Comment link should work without JavaScript');
    await link.click();
    check(reader.url() === base + comments, 'Open the standalone comment form');
    const input = reader.getByRole('textbox', {name:'Write a comment'});
    await input.fill('   ');
    const [rejected] = await Promise.all([
      reader.waitForResponse(r => r.url() === base + comments && r.request().method() === 'POST'),
      reader.getByRole('button', {name:'Post comment'}).click(),
    ]);
    check(rejected.status() === 422 && await reader.title() === 'Write a comment', 'Keep the standalone form on a rejected POST');
    check(await input.inputValue() === '   ' && await input.getAttribute('aria-invalid') === 'true',
      'Preserve the rejected comment and mark it invalid');
    check(await reader.getByRole('alert').filter({hasText:'Écrivez un commentaire'}).count() === 1, 'Show one localized comment error');
    check(await reader.locator('form[action="' + comments + '"] input[name="_csrf"]').count() === 1, 'Keep one protected form');
    await reader.getByRole('link', {name:'Back to article'}).click();
    check(reader.url() === base + article, 'Return to the same article without JavaScript');
  } finally { await plain.close(); }
  const inline = await post(comments, {_csrf:token, body:'  '}, {'HX-Request':'true'});
  const inlineHtml = await inline.text();
  check(inline.status() === 422 && inlineHtml.startsWith('<form') && inlineHtml.includes('data-bwf-error-for="body"') &&
    !inlineHtml.includes('Updated'), 'Comment fragment');
  const accepted = await post(comments, {_csrf:token, body:'  Hello  '}, {'HX-Request':'true'});
  check(accepted.status() === 204, 'Comment HTMX success');
  const jsonCreated = await post('/articles', {...fields, title:'JSON title'}, {Accept:'application/json'});
  check(jsonCreated.status() === 201 && (await jsonCreated.json()).slug, 'JSON publication');
  const jsonError = await post('/articles', {...fields, title: '  '}, {Accept:'application/json'});
  check(jsonError.status() === 422 && jsonError.headers()['content-type'].startsWith('application/json'), 'JSON negotiation');
  check((await jsonError.json()).some(issue => issue.field === 'title' && issue.message), 'JSON field error');
  const mixedCase = await post('/articles', {...fields, title:' '}, {'Content-Type':'Application/X-Www-Form-Urlencoded; charset=UTF-8'});
  check(mixedCase.status() === 422, 'Case-insensitive form content type');
  const wrongType = await post('/articles', fields, {'Content-Type':'application/x-www-form-urlencoded-invalid'});
  check(wrongType.status() === 415, 'Reject other form content types');
  const auth = await post('/articles', {...fields, _csrf: ''});
  check(auth.status() === 403, 'CSRF precedes form validation');
  return 'PASS Journal contract errors, create and edit, HTML/HTMX/JSON, Unicode and CSRF';
}
