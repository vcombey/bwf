// Run against Journal. A first visit to /register creates a session without signing in.
async page => {
  const base = new URL(page.url()).origin;
  const browser = page.context().browser();
  const check = (ok, message) => { if (!ok) throw new Error(message); };
  // Neither a different rejection nor a transient retry grants another page GET.
  for (const replies of [['expired', 'auth'], ['gone', 'retry', 'expired']]) {
    const tab = await browser.newPage();
    try {
      let reads = 0, attempts = 0;
      tab.on('request', request => { if (request.url() === base + '/') reads++; });
      await tab.routeWebSocket('**/_bwf/live', socket => socket.onMessage(frame => {
        if (!frame.startsWith('+') || attempts >= replies.length) return;
        const id = frame.slice(1).split('\n')[0];
        socket.send([id, replies[attempts++], ''].join('\n'));
      }));
      await tab.addInitScript(() => {
        document.addEventListener('bwf:refresh-error', () => window.rejected = true);
      });
      await tab.goto(base + '/');
      for (let i = 0; i < 100 && reads <= 2 && !await tab.evaluate(() => window.rejected); i++) {
        await tab.waitForTimeout(20);
      }
      check(reads === 2 && attempts === replies.length && await tab.evaluate(() => window.rejected),
        `${replies.join(' → ')}: ${reads} GET /, ${attempts} replies`);
    } finally {
      await tab.close();
    }
  }
  for (const [scenario, expectedReads, expectedExpired] of [
    ['register', 2, 0],
    ['rotated', 3, 1],
    ['blocked', 2, 2],
  ]) {
    const context = await browser.newContext();
    try {
      const tab = await context.newPage();
      let reads = 0, subscriptions = 0, expired = 0, confirmations = 0;
      tab.on('request', request => {
        if (request.url() === base + '/' && request.method() === 'GET') reads++;
      });
      tab.on('websocket', socket => {
        socket.on('framesent', ({payload}) => { if (payload.startsWith('+')) subscriptions++; });
        socket.on('framereceived', ({payload}) => {
          const status = payload.split('\n', 2)[1];
          if (status === 'expired') expired++;
          if (expired && /^[a-f0-9]{64}$/.test(status)) confirmations++;
        });
      });
      if (scenario === 'blocked') {
        // Simulate a server that has lost every subscription, even after a fresh GET.
        await tab.addInitScript(() => {
          window.refreshErrors = 0;
          document.addEventListener('bwf:refresh-error', () => window.refreshErrors++);
          const send = WebSocket.prototype.send;
          WebSocket.prototype.send = function (frame) {
            if (frame.startsWith('+')) {
              const [id, , snapshot] = frame.split('\n');
              frame = [id, '0'.repeat(64), snapshot].join('\n');
            }
            return send.call(this, frame);
          };
        });
      }
      await tab.goto(base + '/');
      for (let i = 0; i < 100 && !subscriptions; i++) await tab.waitForTimeout(20);
      check(subscriptions, scenario + ': missing initial subscription');
      const original = await tab.evaluateHandle(() => document);
      if (scenario === 'register') {
        await tab.locator('a[href="/register"]').first().click();
        await tab.waitForURL(base + '/register');
      } else if (scenario === 'rotated') {
        await context.clearCookies();
      }
      if (scenario !== 'blocked') {
        await tab.getByRole('link', {name: 'Journal', exact: true}).click();
        await tab.waitForURL(base + '/');
      }
      for (let i = 0; i < 100 && subscriptions < expectedReads; i++) await tab.waitForTimeout(20);
      if (scenario === 'rotated') {
        for (let i = 0; i < 100 && !confirmations; i++) await tab.waitForTimeout(20);
        check(confirmations > 0, 'No render confirming the new session');
      }
      if (scenario === 'blocked') await tab.waitForFunction(() => window.refreshErrors > 0, null, {timeout: 2000});
      await tab.waitForTimeout(300);
      check(await original.evaluate(doc => doc === document), 'Unexpected document reload');
      check(reads === expectedReads && subscriptions === expectedReads && expired === expectedExpired,
        `${scenario}: ${reads} GET /, ${subscriptions} subscriptions, ${expired} expired`);
    } finally {
      await context.close();
    }
  }
  return 'PASS session creation, confirmed cookie rotation, repeated and alternating rejections';
}
