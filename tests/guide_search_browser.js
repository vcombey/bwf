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
    ['#htmx-query', '.htmx-pagination', '.htmx-markup'].map(selector =>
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
  if (before.some((top, i) => top !== after[i])) throw Error('Search moved the input, pagination or following content')
}
