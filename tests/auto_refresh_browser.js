// Run against the Journal in a disposable database. See docs/auto-refresh.md.
async page => {
  const base = await page.evaluate(() => location.origin);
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

  async function write(page, button, route, status = 204) {
    const url = page.url();
    const pending = page.waitForResponse(response =>
      response.request().method() === 'POST' && response.url().split('?')[0] === base + route);
    await button.click();
    const response = await pending;
    check(response.status() === status, route + ' returned ' + response.status());
    if (status === 204) {
      check((await response.text()) === '' && !response.headers().location && !response.headers()['hx-redirect'],
        route + ' returned content or a redirect');
    }
    check(page.url() === url, route + ' changed the URL');
  }

  try {
    const [article, token] = await register(author, tag + 'a');
    const [feed] = await register(reader, tag + 'b');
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
    let connections = 0;
    feed.on('websocket', () => { connections++; });
    await feed.goto(base + '/?tag=' + tag);

    await feed.getByRole('link', {name: 'Next'}).click();
    await feed.waitForURL(/page=1/);
    await feed.waitForFunction(() => document.querySelectorAll('.entry-card').length === 1);
    await feed.evaluate(() => window.originalFeed = document.getElementById('article-feed'));

    let automaticReads = 0;
    for (const p of [feed, article]) p.on('request', req => {
      if (req.method() === 'GET' && ['fetch','xhr','document'].includes(req.resourceType())) automaticReads++;
    });
    const feedUrl = feed.url();
    await write(feed, feed.getByRole('button', {name: 'Favorite article'}), first + '/favorite');
    await feed.getByRole('button', {name: 'Remove favorite'}).waitFor();
    check(feed.url() === feedUrl, 'Favorite changed the paginated feed URL');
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

    check(automaticReads === 0, "Auto Refresh issued a browser GET");
    const readerArticle = await reader.newPage();
    await readerArticle.goto(base + first);
    const submission = readerArticle.getByRole('textbox', {name: 'Write a comment'});
    const post = readerArticle.getByRole('button', {name: 'Post comment'});
    await submission.fill('   ');
    await write(readerArticle, post, first + '/comments', 422);
    await readerArticle.getByRole('alert').waitFor();
    check(await submission.inputValue() === '   ', 'Invalid submission cleared the draft');

    const comment = 'Live comment ' + tag;
    await submission.fill(comment);
    await write(readerArticle, post, first + '/comments');
    await readerArticle.waitForFunction(() => document.querySelector('textarea[name="body"]').value === '');
    await article.getByText(comment, {exact: true}).waitFor();
    check(await draft.inputValue() === 'unfinished comment', 'Live comment cleared another tab’s draft');
    await write(readerArticle, readerArticle.getByRole('button', {name: 'Delete comment'}), first + '/comments/delete');
    await article.getByText(comment, {exact: true}).waitFor({state: 'detached'});
    check(readerArticle.url() === base + first, 'Comment mutation navigated away from the article');

    const profile = '/profile/' + tag + 'a';
    await write(readerArticle, readerArticle.getByRole('button', {name: 'Follow ' + tag + 'a'}), profile + '/follow');
    await readerArticle.getByRole('button', {name: 'Unfollow ' + tag + 'a'}).waitFor();
    const profileUrl = base + profile + '/favorites?page=1';
    await readerArticle.goto(profileUrl);
    await write(readerArticle, readerArticle.getByRole('button', {name: 'Unfollow ' + tag + 'a'}), profile + '/unfollow');
    await readerArticle.getByRole('button', {name: 'Follow ' + tag + 'a'}).waitFor();
    check(readerArticle.url() === profileUrl, 'Unfollow changed the profile tab or page');
    check(automaticReads === 0, 'Comment or follow triggered a GET in the watching tabs');

    check(connections === 1, 'Pagination or favorite opened an extra WebSocket');
    // Exercise the real socket teardown used by the browser's back/forward cache.
    await feed.evaluate(() => window.dispatchEvent(new PageTransitionEvent('pagehide', {persisted: true})));
    await reader.setOffline(true);
    await edit('Reconnected ' + tag);
    await article.getByRole('heading', {name: 'Reconnected ' + tag}).waitFor();
    check(await feed.getByRole('heading', {name: 'Updated ' + tag}).count() === 1, 'Detached socket patched the feed');
    await reader.setOffline(false);
    await feed.evaluate(() => window.dispatchEvent(new PageTransitionEvent('pageshow', {persisted: true})));
    await feed.getByRole('heading', {name: 'Reconnected ' + tag}).waitFor({timeout: 20000});
    check(connections === 2, 'Expected just one new WebSocket after reconnect');
    check(automaticReads === 0, 'Reconnect fetched HTML from the browser');
    await write(feed, feed.getByRole('button', {name: 'Remove favorite'}), first + '/unfavorite');
    await feed.getByRole('button', {name: 'Favorite article'}).waitFor();
    check(feed.url() === feedUrl && automaticReads === 0, 'Unfavorite reloaded the paginated feed');
    return 'PASS six HTTP 204 writes, live HTML in both sessions, comment validation and drafts, pagination and reconnect without GET';
  } finally {
    await reader.close();
    await author.close();
  }
}
