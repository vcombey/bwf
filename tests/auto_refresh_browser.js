// Run against the Journal in a disposable database. See docs/auto-refresh.md.
async page => {
  const base = new URL(page.url()).origin;
  const tag = 'live' + Date.now();
  const browser = page.context().browser();
  const author = await browser.newContext();
  const reader = await browser.newContext();
  const check = (value, reason) => { if (!value) throw new Error(reason); };

  async function register(context, name) {
    const p = await context.newPage();
    await p.goto(base + '/register');
    await p.getByLabel('Username').fill(name);
    await p.getByLabel('Email').fill(name + '@example.test');
    await p.getByLabel('Password').fill('fixture-' + name);
    await p.getByRole('button', {name: 'Create account'}).click();
    await p.waitForURL(base + '/');
    await p.goto(base + '/editor');
    return [p, await p.locator('input[name="_csrf"]').inputValue()];
  }

  try {
    const [article, token] = await register(author, tag + 'a');
    const [feed, readerToken] = await register(reader, tag + 'b');
    let first;
    for (let i = 0; i < 11; i++) {
      const res = await author.request.post(base + '/articles', {maxRedirects: 0, form: {
        _csrf: token, title: tag + ' ' + i, description: 'Live', body: '**Initial**', tags: tag,
      }});
      check(res.status() === 303, 'Create article');
      if (!i) first = res.headers().location;
    }
    await article.goto(base + first);
    const draft = article.getByRole('textbox', {name: 'Write a comment'});
    await draft.fill('unfinished comment');
    await article.evaluate(() => window.originalDraft = document.activeElement);
    await feed.goto(base + '/?tag=' + tag);
    await feed.getByRole('link', {name: 'Next'}).click();
    await feed.waitForURL(/page=1/);
    await feed.waitForFunction(() => document.querySelectorAll('.entry-card').length === 1);
    await feed.evaluate(() => window.originalFeed = document.getElementById('article-feed'));

    await feed.getByRole('button', {name: 'Favorite article'}).click();
    await article.waitForFunction(() => document.querySelector('[aria-label="Favorite article"]').textContent.includes('1'));
    check(await draft.inputValue() === 'unfinished comment', 'Page refresh lost the draft');
    check(await article.evaluate(() => document.activeElement === window.originalDraft), 'Page refresh lost focus');
    check(await article.locator('[data-markdown] strong').textContent() === 'Initial', 'Markdown after morph');

    const slug = first.split('/').pop();
    const edit = async title => {
      const res = await author.request.post(base + '/editor/' + slug, {maxRedirects: 0, form: {
        _csrf: token, title, description: 'New description', body: '**Changed**', tags: tag,
      }});
      check(res.status() === 303, 'Edit article');
    };
    await edit('Updated ' + tag);
    await feed.getByRole('heading', {name: 'Updated ' + tag}).waitFor();
    await article.getByRole('heading', {name: 'Updated ' + tag}).waitFor();
    check(await feed.evaluate(() => document.getElementById('article-feed') === window.originalFeed), 'Lost fragment root');
    check(await article.locator('[data-markdown] strong').textContent() === 'Changed', 'New Markdown after morph');
    check(await feed.getByRole('button', {name: 'Remove favorite'}).count() === 1, 'Lost viewer-specific favorite state');

    // A comment affects the article page, but its topic is absent from the feed subscription.
    let reads = 0;
    feed.on('request', req => { if (req.resourceType() === 'fetch') reads++; });
    const comment = await reader.request.post(base + first + '/comments', {maxRedirects: 0,
      form: {_csrf: readerToken, body: 'Live comment ' + tag}});
    check(comment.status() === 303, 'Post comment');
    await article.getByText('Live comment ' + tag, {exact: true}).waitFor();
    check(reads === 0, 'Unrelated notification reloaded the feed');
    check(await draft.inputValue() === 'unfinished comment', 'Second page refresh lost the draft');

    // Dropping the stream and editing while disconnected exercises catch-up on LISTEN/subscribe.
    await reader.setOffline(true);
    await edit('Reconnected ' + tag);
    await article.getByRole('heading', {name: 'Reconnected ' + tag}).waitFor();
    await reader.setOffline(false);
    await feed.getByRole('heading', {name: 'Reconnected ' + tag}).waitFor({timeout: 20000});
    // Exercise both fragment contracts on the same document, including a slot first loaded by HTMX.
    const fixture = await reader.newPage();
    const hits = {left: 0, right: 0};
    const held = {};
    await fixture.route(base + '/_refresh-test/**', async route => {
      const path = new URL(route.request().url()).pathname.split('/').pop();
      let body;
      if (path === 'host') {
        body = '<html><head><script defer src="/static/htmx.min.js"></script><script type="module" src="/static/bwf-auto-refresh.mjs"></script></head><body>' +
          '<section id="left" hx-trigger="load" hx-get="/_refresh-test/left" hx-swap="innerHTML"></section>' +
          '<div id="right" data-bwf-refresh="favorites" data-bwf-refresh-url="/_refresh-test/right"></div></body></html>';
      } else {
        hits[path]++;
        if (held[path]) await held[path];
        body = path === 'left'
          ? '<meta name="bwf-refresh-contents" content="comments" data-bwf-refresh-url="/_refresh-test/left"><span>' + hits.left + '</span>'
          : '<div id="right" data-bwf-refresh="favorites" data-bwf-refresh-url="/_refresh-test/right">' + hits.right + '</div>';
      }
      // A detached slot aborts its pending fetch.
      await route.fulfill({status: 200, contentType: 'text/html', body}).catch(() => {});
    });
    await fixture.goto(base + '/_refresh-test/host');
    await fixture.waitForFunction(() => +document.querySelector('#left span')?.textContent >= 2 &&
      +document.querySelector('#right').textContent >= 1);
    const previous = {...hits};
    const posted = await author.request.post(base + first + '/comments', {maxRedirects: 0,
      form: {_csrf: token, body: 'Independent ' + tag}});
    check(posted.status() === 303, 'Post second comment');
    await fixture.waitForFunction(n => +document.querySelector('#left span').textContent > n, previous.left);
    check(hits.right === previous.right, 'Unrelated sibling refreshed');
    let release;
    held.right = new Promise(resolve => { release = resolve; });
    await reader.request.post(base + first + '/unfavorite', {maxRedirects: 0, form: {_csrf: readerToken}});
    // Wait for the request to enter the route handler before removing its target.
    for (let i = 0; hits.right === previous.right && i < 100; i++) await new Promise(r => setTimeout(r, 25));
    check(hits.right > previous.right, 'No pending fragment fetch');
    await fixture.evaluate(() => document.getElementById('right').remove());
    release();
    await fixture.waitForFunction(() => !document.getElementById('right'));
    await fixture.close();
    return 'PASS full pages, paginated fragments, separate viewers, draft/focus/Markdown, reconnect, independent inner/outer swaps and detached target';
  } finally {
    await reader.close();
    await author.close();
  }
}
