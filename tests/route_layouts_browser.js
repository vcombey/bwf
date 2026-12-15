// Run with playwright-cli run-code on a local app serving the Bwf static assets.
async page => {
  const origin = new URL(page.url()).origin;
  const check = (ok, message) => { if (!ok) throw new Error(message); };
  const render = (name, project = 'a', root = 'app') => `<!doctype html>
    <html hx-boost="true" ${root ? 'data-bwf-root="' + root + '"' : ''}><head>
      <title>${name}</title>
      <script>window.loadedRoot = "${root}"</script>
      <meta name="htmx-config" content='{"historyRestoreAsHxRequest":false,"allowScriptTags":false,"defaultSettleDelay":0}'>
      <script defer src="/static/htmx.min.js"></script>
      <script type="module" src="/static/bwf-htmx.mjs"></script>
      ${name === 'live' ? '<script type="module" src="/static/bwf-auto-refresh.mjs"></script>' : ''}
    </head><body ${name === 'next' ? 'hx-history="false"' : ''}>
      ${name.startsWith('live') ? '<meta name="bwf-auto-refresh" data-bwf-subscription="' + (name === 'live' ? 'a' : 'c').repeat(64) + '">' : ''}
      <header><input id="global"></header>
      <section data-bwf-layout="projects">
        ${name === 'next' ? '<nav>New data before the layout</nav>' : ''}
        <nav data-bwf-layout="project/${project}">
        <details><summary>Menu</summary><span>${name}</span></details>
        <input id="filter"><output>${name}</output>
        <main data-bwf-page><input id="draft"><a href="/layouts/next">Next</a>
          <a href="/layouts/other">Other</a><a href="/layouts/legacy-two">Legacy</a><a href="/layouts/live-two">Live</a>
          <button hx-get="/layouts/other" hx-target="body" hx-swap="none ignoreTitle:true">Check</button>
          <button hx-get="/layouts/login" hx-target="output" hx-select="output" hx-swap="innerHTML ignoreTitle:true">Fragment</button>
          <a href="/layouts/login">Login</a>
          <form action="/layouts/save" method="post"><button>Save</button></form>
          <form action="/layouts/logout" method="post"><button>Logout</button></form></main>
      </nav></section>
    </body></html>`;
  const openMenu = () => page.evaluate(() => document.querySelector('details[open] span')?.textContent);
  const requests = [];
  let nextRoot = 'app';
  await page.route(origin + '/layouts/**', route => {
    const name = new URL(route.request().url()).pathname.split('/').pop();
    requests.push([route.request().method(), name, route.request().resourceType()].join(' '));
    if (name === 'logout') return route.fulfill({headers: {'HX-Location': '/layouts/login'}});
    const root = name.startsWith('legacy') ? null : name === 'next' ? nextRoot :
      ['login', 'save'].includes(name) ? 'auth' : 'app';
    return route.fulfill({contentType: 'text/html', body: render(name, name === 'other' ? 'b' : 'a', root)});
  });
  await page.goto(origin + '/layouts/legacy');
  await page.fill('#global', 'legacy');
  requests.length = 0;
  await page.click('a[href="/layouts/legacy-two"]');
  await page.waitForURL(origin + '/layouts/legacy-two');
  check(requests.join(',') === 'GET legacy-two xhr' && await page.inputValue('#global') === '',
    'Changed the default HTMX swap for unmarked applications');

  await page.goto(origin + '/layouts/first');
  requests.length = 0;
  await page.click('text=Save');
  await page.waitForFunction(() => document.title === 'save');
  check(requests.join(',') === 'POST save xhr', 'Fetched a POST-only route again');
  check(await page.evaluate(() => window.loadedRoot === 'app' && document.documentElement.dataset.bwfRoot === 'app'),
    'POST-only response changed the identity of the running document');
  await page.click('text=Login');
  await page.waitForURL(origin + '/layouts/login');
  check(requests.join(',') === 'POST save xhr,GET login xhr,GET login document' &&
    await page.evaluate(() => window.loadedRoot === 'auth'), 'GET after POST did not load the new root scripts');

  await page.goto(origin + '/layouts/first');
  const nav = await page.locator('nav[data-bwf-layout]').elementHandle();
  await page.click('summary');
  await page.fill('#global', 'shared');
  await page.fill('#filter', 'search');
  await page.fill('#draft', 'private');
  await page.click('text=Fragment');
  await page.waitForFunction(() => document.querySelector('output').textContent === 'login');
  check(await page.inputValue('#draft') === 'private', 'A fragment replaced the document');
  const checked = page.waitForResponse(res => res.url() === origin + '/layouts/other');
  await page.click('text=Check');
  await (await checked).finished();
  check(await page.inputValue('#draft') === 'private', 'Overrode an explicit no-swap request');
  await page.click('text=Next');
  await page.waitForURL(origin + '/layouts/next');
  check(await nav.evaluate(node => node === document.querySelector('nav[data-bwf-layout]')), 'Replaced common layout');
  check(await page.inputValue('#global') === 'shared' && await page.inputValue('#filter') === 'search',
    'Lost layout inputs');
  check(await openMenu() === 'next', 'Navigation lost menu state or content');
  check(await page.inputValue('#draft') === '', 'Leaked previous page input');
  check(await page.textContent('output') === 'next' && await page.title() === 'next', 'Stale layout data');

  requests.length = 0;
  await page.fill('#filter', 'latest');
  await page.goBack();
  await page.waitForFunction(() => document.title === 'first');
  check(await nav.evaluate(node => node.isConnected) && await page.inputValue('#filter') === 'latest',
    'History cache replaced common layout');
  check(requests.length === 0, 'Cached back navigation issued a network request');
  await page.goForward();
  await page.waitForFunction(() => document.title === 'next');
  check(requests.join(',') === 'GET next xhr', 'Expected a history fetch');
  check(await nav.evaluate(node => node.isConnected) && await page.inputValue('#filter') === 'latest',
    'History fetch replaced common layout');

  const section = await page.locator('section').elementHandle();
  await page.click('text=Other');
  await page.waitForURL(origin + '/layouts/other');
  check(!await page.locator('details').evaluate(node => node.open), 'Navigation reused menu across projects');
  check(await section.evaluate(node => node.isConnected), 'Replaced parent on parameter change');
  check(await nav.evaluate(node => !node.isConnected) && await page.inputValue('#filter') === '',
    'Reused child or its keyed input across a parameter change');

  requests.length = 0;
  await page.click('text=Logout');
  await page.waitForURL(origin + '/layouts/login');
  check(requests.join(',') === 'POST logout xhr,GET login xhr,GET login document',
    'Expected one mutation and a full GET on root change, got ' + requests);
  check(await page.inputValue('#global') === '', 'Kept state across document roots');

  await page.goto(origin + '/layouts/next');
  await page.click('text=Other');
  await page.waitForURL(origin + '/layouts/other');
  nextRoot = 'changed';
  requests.length = 0;
  const loaded = page.waitForResponse(res => res.request().isNavigationRequest() && res.url() === origin + '/layouts/next');
  await page.goBack();
  await loaded;
  await page.locator('html[data-bwf-root="changed"]').waitFor();
  check(requests.join(',') === 'GET next xhr,GET next document', 'History changed root in place');

  let refresh;
  await page.routeWebSocket('**/_bwf/live', socket => socket.onMessage(frame => {
    if (frame.startsWith('+')) refresh = html => socket.send([frame.slice(1).split('\n')[0], 'b'.repeat(64), html].join('\n'));
  }));
  await page.goto(origin + '/layouts/live');
  for (let i = 0; i < 100 && !refresh; i++) await page.waitForTimeout(20);
  check(refresh, 'No live subscription');
  refresh = null;
  await page.click('a[href="/layouts/live-two"]');
  await page.waitForURL(origin + '/layouts/live-two');
  for (let i = 0; i < 100 && !refresh; i++) await page.waitForTimeout(20);
  check(refresh, 'Live navigation lost subscription');
  const liveNav = await page.locator('nav[data-bwf-layout]').elementHandle();
  await page.click('summary');
  await page.fill('#filter', 'local');
  await page.fill('#draft', 'draft');
  refresh(render('live-update'));
  await page.waitForFunction(() => document.title === 'live-update');
  check(await openMenu() === 'live-update', 'Live update lost menu state or content');
  check(await liveNav.evaluate(node => node.isConnected) && await page.inputValue('#filter') === 'local' &&
    await page.inputValue('#draft') === 'draft', 'Live update lost drafts');
  refresh(render('live-other', 'b'));
  await page.waitForFunction(() => document.title === 'live-other');
  check(!await page.locator('details').evaluate(node => node.open), 'Live update reused menu across projects');
  check(await liveNav.evaluate(node => !node.isConnected) && await page.inputValue('#filter') === '',
    'Live update leaked state across project identities');

  requests.length = 0;
  const reloaded = page.waitForResponse(res => res.request().isNavigationRequest() && res.url() === origin + '/layouts/live-two');
  refresh(render('live-auth', 'b', 'auth'));
  await reloaded;
  check(requests.join(',') === 'GET live-two document', 'Live root change did not load a document');
  return 'PASS persistent route layouts';
}
