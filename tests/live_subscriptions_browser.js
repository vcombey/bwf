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
  await wait(() => connections[0]?.length === 1);
  const sent = connections[0];
  const subscribe = frame => /^\+\d+\n[0-9a-f]{64}\n(?:-|[0-9a-f]{64})$/.test(frame);
  check(subscribe(sent[0]), 'Expected only the subscription of the HTTP page');
  await page.addScriptTag({url: '/static/htmx.min.js'});
  await page.evaluate(() => htmx.ajax('GET', '/conditional?slug=next', {target: '#articles', swap: 'outerHTML'}));
  const conditional = await page.locator('#conditional').getAttribute('data-bwf-subscription');
  await wait(() => sent.some(frame => frame.split('\n')[1] === conditional));
  await page.evaluate(() => htmx.ajax('GET', '/comments', {target: '#comments', swap: 'innerHTML'}));
  const comments = await page.locator('#comments meta').getAttribute('data-bwf-subscription');
  await wait(() => sent.some(frame => frame.split('\n')[1] === comments));
  const generation = sent.findLast(frame => frame.split('\n')[1] === comments).split('\n')[0].slice(1);
  await page.locator('#comments').evaluate(el => el.remove());
  await wait(() => sent.includes('-' + generation));
  check(connections.length === 1, 'A fragment opened a second connection');
  await page.evaluate(() => window.dispatchEvent(new PageTransitionEvent('pagehide')));
  await page.evaluate(() => window.dispatchEvent(new PageTransitionEvent('pageshow')));
  await wait(() => connections[1]?.length >= 2);
  check(connections[1].length === 2 && connections[1].every(subscribe) &&
    connections[1].some(frame => frame.split('\n')[1] === conditional), 'Reconnect lost the surviving fragment');
  return 'PASS page and independently rendered fragments on one socket, removal and reconnect';
}
