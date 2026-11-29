// Run with playwright-cli run-code against the local BWF guide.
async page => {
  await page.emulateMedia({ reducedMotion: 'reduce' })
  await page.setViewportSize({ width: 375, height: 850 })
  await page.goto(new URL('/#htmx', page.url()).href)
  await page.evaluate(() => document.fonts.ready)
  const input = page.getByLabel('Search the guide')
  const loader = page.locator('.htmx-search #htmx-loading')
  await input.focus()
  await input.evaluate(el => el.scrollIntoView({ block: 'center' }))

  const positions = () => page.evaluate(() =>
    ['#htmx-query', '#htmx-results', '.htmx-markup'].map(selector =>
      document.querySelector(selector).getBoundingClientRect().top))
  const before = await positions()
  let received
  const request = new Promise(resolve => { received = resolve })
  await page.route('**/browse?**', route => received(route), { times: 1 })
  const settled = page.evaluate(() => new Promise(resolve =>
    document.addEventListener('htmx:afterSettle', () => requestAnimationFrame(() => resolve()), { once: true })))
  await input.fill('zzzzzz')
  if (!await loader.isVisible()) throw Error('Loader hidden during debounce')
  const route = await request
  if (!await loader.isVisible()) throw Error('Loader hidden during request')
  await route.continue()
  await settled
  await page.locator('.htmx-empty').waitFor()
  await loader.waitFor({ state: 'hidden' })
  const after = await positions()
  if (before.some((top, i) => top !== after[i])) throw Error('Search moved the input, results or following content')

  await page.goBack()
  const results = page.getByRole('region', { name: 'Search results' })
  const more = results.getByRole('link', { name: 'Load more chapters' })
  await more.waitFor()
  const snippet = await page.locator('.htmx-markup pre').filter({ hasText: 'intersect once' }).innerText()
  const matchesCode = await more.evaluate((link, html) => {
    const example = new DOMParser().parseFromString(html, 'text/html').querySelector('li a')
    return example && example.getAttributeNames().every(name => example.getAttribute(name) === link.getAttribute(name))
  }, snippet)
  if (!matchesCode) throw Error('The infinite scroll example differs from the live link')

  const links = results.locator('a[href^="/chapitres/"]')
  const total = parseInt(await page.locator('#htmx-guide-count').innerText(), 10)
  const url = page.url()
  while (await more.count()) {
    const loaded = await links.count()
    await results.evaluate(el => { el.scrollTop = el.scrollHeight })
    await links.nth(loaded).waitFor({ state: 'attached' })
    if (await links.count() > total) throw Error('Too many chapters appended')
  }
  const hrefs = await links.evaluateAll(elements => elements.map(link => link.href))
  if (hrefs.length !== total || new Set(hrefs).size !== total || page.url() !== url) {
    throw Error('Scrolling lost or duplicated a chapter, or changed the URL')
  }
}
