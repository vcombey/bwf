// Run against the static export's home URL, including its deployment base path.
async page => {
  const home = new URL(page.url());
  const documents = [];
  const failures = [];
  page.on('pageerror', error => failures.push(error.message));
  page.on('request', request => {
    if (request.resourceType() === 'document' && request.frame() === page.mainFrame()) documents.push(request.url());
  });
  const original = await page.evaluateHandle(() => document);
  async function check(path, lang, sheet) {
    await page.waitForURL(url => url.pathname === new URL(path, home).pathname);
    await page.waitForFunction(([lang, sheet]) =>
      document.documentElement.lang === lang && [...document.styleSheets].some(css => css.href?.endsWith(sheet)), [lang, sheet]);
    if (documents.length || !await original.evaluate(doc => doc === document)) throw Error('Hard navigation to ' + path);
  }

  await page.locator('.site-nav').getByRole('link', {name: 'Docs'}).click();
  await check('guide/', 'en', '/guide.css');
  await page.locator('main a[href*="/chapitres/installation/"]').first().click();
  await check('chapitres/installation/', 'en', '/guide.css');
  await page.locator('.guide-language').click();
  await check('fr/chapitres/installation/', 'fr', '/guide.css');
  await page.locator('.library a[href*="/chapitres/journal/"]').click();
  await check('fr/chapitres/journal/', 'fr', '/guide.css');
  const search = page.locator('.mast input[name=q]');
  await search.fill('SQL');
  await search.press('Enter');
  await check('fr/recherche/', 'fr', '/guide.css');
  await page.locator('[data-search-text][hidden]').first().waitFor({state: 'attached'});
  if (await search.inputValue() !== 'SQL') throw Error('Lost search after navigation');

  await page.locator('.brand').click();
  await check('./', 'en', '/landing.css');
  await page.goBack();
  await check('fr/recherche/', 'fr', '/guide.css');
  await page.goForward();
  await check('./', 'en', '/landing.css');
  await page.locator('.sql-demo .type-links').waitFor({state: 'attached'});
  const demo = page.locator('.openapi-demo');
  await demo.locator('.openapi-box').first().getByLabel('Generated Bend password type').waitFor();
  if (await demo.locator('iframe').count()) throw Error('Unexpected embedded API preview');
  if (failures.length) throw Error(failures.join('\n'));
  return 'PASS root boost across layouts, chapters, language, search and history';
}
