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
    const username = p.getByLabel('Username');
    const password = p.getByLabel('Password', {exact: true});
    await p.getByLabel('Email').fill(name + '@example.test');
    await username.fill('.');
    await password.fill('x'.repeat(257));
    // Exercise the server rejection even though the generated pattern rejects this locally.
    await p.locator('form[action="/register"]').evaluate(form => form.noValidate = true);
    let firstSubmit = true;
    await p.route(base + '/register', async route => {
      if (firstSubmit && !route.request().headers()['bwf-validate']) {
        firstSubmit = false;
        await username.fill(name);
      }
      await route.continue();
    });
    const invalid = p.waitForResponse(res => res.status() === 422 && res.request().method() === 'POST' && res.url() === base + '/register');
    await p.getByRole('button', {name: 'Create account'}).click();
    const passwordError = p.locator('ui-field-error[data-bwf-error-for="password"][role="alert"]');
    await passwordError.waitFor();
    const invalidHtml = await (await invalid).text();
    check(invalidHtml.includes('data-bwf-error-for="username"'), 'Controller did not send the username error');
    check(!invalidHtml.includes('x'.repeat(257)), 'Server echoed the password');
    check((await passwordError.textContent()).trim() === 'Use at most 256 characters', 'Missing password error in the view slot');
    check(await passwordError.getAttribute('data-slot') === 'field-error', 'Missing password error style');
    check((await password.getAttribute('aria-describedby')).split(' ').includes(await passwordError.getAttribute('id')), 'Password error is not described by its control');
    check(await username.inputValue() === name && await username.getAttribute('aria-invalid') === null, 'A stale username error overwrote a newer draft');
    check(await password.inputValue() === 'x'.repeat(257), 'Validation changed the password entered in this tab');
    await password.fill('fixture-' + name);
    const showPassword = p.getByRole('button', {name: 'Show password'});
    await showPassword.press('Space');
    check(await password.getAttribute('type') === 'text', 'UI SDK did not reveal the password');
    await showPassword.press('Space');
    check(await password.getAttribute('type') === 'password', 'UI SDK did not hide the password');
    const original = await p.evaluateHandle(() => document);
    const pending = p.waitForRequest(req => req.method() === 'POST' && !req.headers()['bwf-validate'] && req.url() === base + '/register');
    await p.getByRole('button', {name: 'Create account'}).click();
    check((await pending).headers()['hx-boosted'] === 'true', 'Registration did not inherit hx-boost');
    await p.waitForURL(base + '/');
    await p.getByRole('link', {name: 'Write', exact: true}).click();
    await p.waitForURL(base + '/editor');
    check(await original.evaluate(doc => doc === document), 'Registration or editor navigation reloaded the document');
    await p.locator('input[name="_csrf"]').waitFor({state: 'attached'});
    await p.getByRole('link', {name: 'Journal', exact: true}).click();
    await p.waitForURL(base + '/');
    await p.locator('#article-feed').waitFor();
    await p.getByRole('link', {name: 'Write', exact: true}).click();
    await p.waitForURL(base + '/editor');
    check(await original.evaluate(doc => doc === document), 'Registration or editor navigation reloaded the document');
    return [p, await p.locator('input[name="_csrf"]').inputValue()];
  }

  async function write(page, button, route, status = 204, method = 'POST') {
    const url = page.url();
    const pending = page.waitForResponse(response =>
      response.request().method() === method && response.url().split('?')[0] === base + route);
    await button.click();
    const response = await pending;
    check(response.status() === status, route + ' returned ' + response.status());
    if (status === 204) {
      check((await response.text()) === '' && !response.headers().location && !response.headers()['hx-location'],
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
    let formReads = 0;
    article.on('request', request => {
      if (request.method() === 'GET' && request.url() === base + first + '/comments') formReads++;
    });
    await article.goto(base + first);
    const csrfHeaders = await article.evaluate(() => {
      const token = document.querySelector('meta[name="bwf-csrf"]')?.content;
      const header = (verb, path) => {
        const headers = {};
        document.body.dispatchEvent(new CustomEvent('htmx:configRequest', {
          bubbles: true, detail: {verb, path, headers},
        }));
        return headers['X-CSRF-Token'];
      };
      return {
        local: Boolean(token) && ['post', 'put', 'patch', 'delete'].every(verb => header(verb, '/local') === token),
        external: Boolean(header('delete', '//example.invalid/external')),
        read: Boolean(header('get', '/local')),
      };
    });
    check(csrfHeaders.local && !csrfHeaders.external && !csrfHeaders.read, 'HTMX CSRF header escaped its method or origin scope');
    const draft = article.getByRole('textbox', {name: 'Write a comment'});
    await draft.fill('unfinished comment');
    check(formReads === 1 && article.url() === base + first, 'Load the comment form once without navigating');
    check(await article.title() === tag + ' 0', 'The comment form must keep the article title');
    await article.evaluate(() => window.originalDraft = document.activeElement);
    let connections = 0;
    feed.on('websocket', () => { connections++; });
    await feed.goto(base + '/?tag=' + tag);

    const next = feed.getByRole('link', {name: 'Next'});
    const canonical = '/?tag=' + tag + '&page=1';
    check(await next.getAttribute('href') === canonical, 'Pagination link must open a full page without JavaScript');
    const pageRead = feed.waitForResponse(r => r.url() === base + '/feed?tag=' + tag + '&page=1');
    await next.click();
    const response = await pageRead;
    check(response.request().headers()['hx-target'] === 'article-feed', 'Pagination must target the article feed');
    check(!(await response.text()).includes('<html'), 'Pagination returned a full document');
    await feed.waitForURL(base + canonical);
    await feed.waitForFunction(() => document.querySelectorAll('#article-feed article').length === 1);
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
    const commentError = readerArticle.locator('form[data-bwf-clear-on-204]').getByRole('alert');
    await submission.fill('   ');
    await write(readerArticle, post, first + '/comments', 422);
    await commentError.waitFor();
    check(await commentError.textContent() === 'Write a comment of 1 to 20,000 characters', 'Missing validation message');
    check(await commentError.getAttribute('data-bwf-error-for') === 'body', 'Error was not associated with the comment field');
    check(await commentError.evaluate(el => el.matches('ui-field-error[data-slot="field-error"][match="true"]') &&
      el.childElementCount === 0), 'Expected the comment error directly in ui-field-error');
    check(await submission.getAttribute('aria-describedby') === await commentError.getAttribute('id'), 'Comment error is not described by its control');
    check(await submission.inputValue() === '   ', 'Invalid submission cleared the draft');

    const followRoute = '/profile/' + tag + 'a/follow';
    const followButton = readerArticle.getByRole('button', {name: 'Follow ' + tag + 'a'});
    const followError = readerArticle.locator('form').filter({has: followButton}).getByRole('alert');
    await readerArticle.route(base + followRoute, route => route.fulfill({
      status: 502, contentType: 'text/html', body: '<h1>Gateway error</h1>',
    }), {times: 1});
    await write(readerArticle, followButton, followRoute, 502);
    await followError.waitFor();
    check(await followError.textContent() === 'Request failed. Try again.', 'HTML error did not use the fallback alert');
    check(await commentError.textContent() === 'Write a comment of 1 to 20,000 characters', 'Follow error replaced the comment alert');

    const comment = 'Live comment ' + tag;
    await submission.fill(comment);
    await write(readerArticle, post, first + '/comments');
    await commentError.waitFor({state: 'detached'});
    check(await submission.getAttribute('aria-describedby') === null, 'Comment still references a removed error');
    check(await submission.getAttribute('aria-invalid') !== 'true', 'Corrected comment is still invalid');
    await readerArticle.waitForFunction(() => document.querySelector('textarea[name="body"]').value === '');
    await article.getByText(comment, {exact: true}).waitFor();
    check(await draft.inputValue() === 'unfinished comment', 'Live comment cleared another tab’s draft');
    check(formReads === 1 && await draft.evaluate(el => el === window.originalDraft),
      'An article refresh must keep the original comment form without fetching it again');
    const deleteComment = readerArticle.getByRole('button', {name: 'Delete comment'});
    const commentRoute = await deleteComment.getAttribute('hx-delete');
    check(commentRoute.startsWith(first + '/comments/'), 'Delete comment is missing its path identifier');
    await readerArticle.route(base + commentRoute, route => route.fulfill({
      status: 403, contentType: 'text/plain', body: 'Invalid CSRF token',
    }), {times: 1});
    await write(readerArticle, deleteComment, commentRoute, 403, 'DELETE');
    await deleteComment.getByRole('alert').waitFor();
    await write(readerArticle, deleteComment, commentRoute, 204, 'DELETE');
    await article.getByText(comment, {exact: true}).waitFor({state: 'detached'});
    check(readerArticle.url() === base + first, 'Comment mutation navigated away from the article');

    const sentComment = 'Delayed comment ' + tag;
    const nextDraft = 'Draft started during the request';
    await submission.fill(sentComment);
    await readerArticle.evaluate(() => {
      document.addEventListener('htmx:afterRequest', () => { window.commentRequestCompleted = true; }, {once: true});
    });
    await readerArticle.route(base + first + '/comments', async route => {
      await submission.fill(nextDraft);
      await route.continue();
    }, {times: 1});
    await write(readerArticle, post, first + '/comments');
    await readerArticle.waitForFunction(() => window.commentRequestCompleted === true);
    await article.getByText(sentComment, {exact: true}).waitFor();
    check(await submission.inputValue() === nextDraft, 'Comment response cleared a newer draft');

    const profile = '/profile/' + tag + 'a';
    await write(readerArticle, readerArticle.getByRole('button', {name: 'Follow ' + tag + 'a'}), profile + '/follow');
    await readerArticle.getByRole('button', {name: 'Unfollow ' + tag + 'a'}).waitFor();
    const profileUrl = base + profile + '/favorites?page=1';
    await readerArticle.goto(profileUrl);
    await write(readerArticle, readerArticle.getByRole('button', {name: 'Unfollow ' + tag + 'a'}), profile + '/follow', 204, 'DELETE');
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
    await write(feed, feed.getByRole('button', {name: 'Remove favorite'}), first + '/favorite', 204, 'DELETE');
    await feed.getByRole('button', {name: 'Favorite article'}).waitFor();
    check(feed.url() === feedUrl && automaticReads === 0, 'Unfavorite reloaded the paginated feed');
    const pendingDelete = article.waitForResponse(response =>
      response.request().method() === 'DELETE' && response.url() === base + first);
    await article.getByRole('button', {name: 'Delete article'}).click();
    const deleted = await pendingDelete;
    check(deleted.status() === 200 && deleted.headers()['hx-location'] === '/', 'Delete did not return HX-Location');
    await article.waitForURL(base + '/');
    return 'PASS article deletion and seven HTTP 204 writes, scoped form alerts, comment validation and drafts, pagination and reconnect without GET';
  } finally {
    await Promise.allSettled([reader.close(), author.close()]);
  }
}
