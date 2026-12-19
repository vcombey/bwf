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
  const search = page.waitForResponse(response => response.request() === route.request())
  await route.continue()
  const html = await (await search).text()
  if (html.includes('<html') || !html.includes('id="htmx-results"')) throw Error('Expected the search demo without the landing page')
  await settled
  await page.locator('.htmx-empty').waitFor()
  if (await page.locator('#htmx-guide-count').innerText() !== '0 chapters') throw Error('Search count did not update')
  await loader.waitFor({ state: 'hidden' })
  const after = await positions()
  if (before.some((top, i) => top !== after[i])) throw Error('Search moved the input, results or following content')

  await page.goBack()
  const results = page.getByRole('region', { name: 'Search results' })
  const more = results.locator('li.htmx-more[hx-get]')
  await more.waitFor()
  if (await results.getByRole('link', { name: 'Load more chapters' }).count()) {
    throw Error('Infinite scrolling should not show a manual pagination link')
  }
  const scrollCode = page.locator('.htmx-markup pre').filter({ hasText: 'intersect once' })
  const colors = await scrollCode.evaluate(el => ['.code-tag', '.code-key', '.code-string'].map(selector =>
    getComputedStyle(el.querySelector(selector)).color))
  if (new Set(colors).size !== 3) throw Error('Tags, attributes and values need distinct syntax colors')
  const snippet = await scrollCode.innerText()
  const matchesCode = await more.evaluate((trigger, html) => {
    const example = new DOMParser().parseFromString(html, 'text/html').querySelector('li[hx-get]')
    return example && example.getAttributeNames().every(name => example.getAttribute(name) === trigger.getAttribute(name))
  }, snippet)
  if (!matchesCode) throw Error('The infinite scroll example differs from the live trigger')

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

  await page.goto(new URL('/browse#htmx', page.url()).href)
  await input.focus()
  await input.evaluate(el => el.scrollIntoView({ block: 'center' }))
  const previewUrl = page.url()
  const typed = page.evaluate(() => new Promise(resolve => {
    const field = document.querySelector('#htmx-query')
    const values = []
    function record() {
      values.push(field.value)
      if (field.value === 'HTMX') {
        field.removeEventListener('input', record)
        resolve(values)
      }
    }
    field.addEventListener('input', record)
  }))
  await page.emulateMedia({ reducedMotion: 'no-preference' })
  await page.locator('#htmx-results[data-query="HTMX"]').waitFor()
  if ((await typed).join(',') !== 'H,HT,HTM,HTMX') throw Error('The search was not visibly typed')
  await page.locator('#htmx-results[data-query="PostgreSQL"]').waitFor()
  if (page.url() !== previewUrl) throw Error('Autoplay changed the URL')
  await input.pressSequentially('SQL')
  await page.locator('#htmx-results[data-query="SQL"]').waitFor()
  if (await input.inputValue() !== 'SQL' || new URL(page.url()).searchParams.get('q') !== 'SQL') {
    throw Error('Manual typing did not take over the search')
  }
}
