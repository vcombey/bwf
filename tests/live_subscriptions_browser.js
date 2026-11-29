// Run on the LiveViews fixture. Observe the commands actually sent by Chromium.
async page => {
  const fixture = page.url();
  await page.goto('about:blank');
  const connections = [];
  page.on('websocket', socket => {
    const commands = [];
    connections.push(commands);
    socket.on('framesent', ({payload}) => commands.push(payload));
  });
  const check = (ok, message) => { if (!ok) throw new Error(message); };
  const wait = async predicate => {
    for (let i = 0; i < 100 && !predicate(); i++) await page.waitForTimeout(50);
    check(predicate(), 'Timed out waiting for subscriptions: ' + JSON.stringify(connections.map(c => c.map(s => s.split('\n')[0]))));
  };
  await page.goto(fixture);
  await wait(() => connections.length === 1 && connections[0].length === 3);
  const sent = connections[0];
  const before = sent.slice();
  const id = message => message.split('\n')[0].slice(1);
  const articles = before.find(s => s.endsWith('\n/articles'));
  const comments = before.find(s => s.endsWith('\n/comments'));
  check(articles && comments, 'Missing initial subscriptions');

  await page.addScriptTag({url: '/static/htmx.min.js'});
  await page.evaluate(() => htmx.ajax('GET', '/conditional?slug=next', {target: '#articles', swap: 'outerHTML'}));
  await wait(() => sent.length >= 5);
  check(sent[3] === '-' + id(articles) && sent[4].endsWith('\n/conditional?slug=next'), 'Swap changed unrelated subscriptions');
  await page.locator('#comments').evaluate(el => el.remove());
  await wait(() => sent.length >= 6);
  check(sent[5] === '-' + id(comments), 'Detached fragment stayed subscribed');
  check(connections.length === 1, 'Swap or removal opened another WebSocket');

  await page.evaluate(() => window.dispatchEvent(new PageTransitionEvent('pagehide')));
  await page.evaluate(() => window.dispatchEvent(new PageTransitionEvent('pageshow')));
  await wait(() => connections.length === 2 && connections[1].length >= 2);
  check(connections[1].length === 2 && connections[1].some(s => s.endsWith('\n/conditional?slug=next')) &&
        connections[1].some(s => s.includes('\npage\n')), 'Reconnect did not restore precisely the live subscriptions');
  await page.evaluate(() => {
    window.unchangedFragment = document.getElementById('conditional');
    const target = document.createElement('div');
    target.id = 'comments';
    target.innerHTML = '<meta name="bwf-refresh-contents" data-bwf-refresh-url="/comments">Waiting';
    document.body.append(target);
  });
  await page.waitForFunction(() => /^\d+$/.test(document.querySelector('#comments')?.textContent));
  check(await page.evaluate(() => document.getElementById('conditional') === window.unchangedFragment), 'HTML reached the wrong fragment');
  check(connections.length === 2, 'Adding a new fragment opened a WebSocket');
  return 'PASS page and two fragments share one WebSocket, isolated HTMX swap/removal, one reconnect';
}
