// Run against the static landing, including its deployment base path.
async page => {
  const check = (condition, message) => { if (!condition) throw Error(message) }
  const home = new URL(page.url())
  const failures = []
  page.on('pageerror', error => failures.push(error.message))
  await page.emulateMedia({ reducedMotion: 'reduce' })
  await page.setViewportSize({ width: 1280, height: 900 })
  await page.locator('.site-nav a[href="#code"]').click()
  const root = page.locator('#code')
  const selected = root.locator('.selected .source-text')
  const note = root.locator('.source-note strong')
  const search = root.getByRole('searchbox')
  const path = root.locator('.source-path')
  const open = async name => {
    const tab = root.locator('.source-tours').getByRole('link', { name, exact: true })
    await tab.click()
    await page.waitForFunction(hash => document.querySelector('#code .selected a')?.hash === hash, await tab.getAttribute('href'))
  }
  await selected.waitFor()
  check((await selected.textContent()).includes('def validate'), 'Expected Journal registration')
  check(await root.locator('.selected .syntax-keyword').count() > 0, 'Missing Bend highlighting')
  const archive = await root.locator('[download]').getAttribute('href')
  check(new URL(archive, home).href === new URL('static/singularity/journal.tar.gz', home).href, 'Invalid download prefix')
  await root.locator('.source-row').filter({ hasText: 'GenApi.fields_Register' }).hover()
  check((await note.textContent()).includes('Field rules'), 'Missing hover explanation')
  await root.locator('.source-text a').filter({ hasText: 'fields_Register' }).click()
  await selected.filter({ hasText: 'def fields_Register' }).waitFor()
  check(await path.textContent() === 'Gen/Api.bend', 'Broken cross-file reference')
  await page.goBack()
  await selected.filter({ hasText: 'def validate' }).waitFor()
  const tour = ['Registration', 'OpenAPI', 'Generated types', 'HTMX', 'Translations', 'TypedSQL', 'Auto Refresh', 'MCP', 'Proofs']
  for (const name of tour) {
    await open(name)
    check(await root.locator('.selected.explained').count() === 1, 'No note for ' + name)
    if (name === 'Generated types') check((await selected.textContent()).includes('Url.Proof('), 'Missing proof')
    if (name === 'HTMX') check(await root.locator('pre form, pre input').count() === 0, 'Source became active markup')
    if (name === 'TypedSQL') check(await root.locator('.syntax-parameter').count() > 0, 'SQL parameters missing')
  }
  await search.fill('no-such-file-in-journal')
  await root.getByText('No matching files.').waitFor()
  await search.fill('def username_message')
  await search.press('Enter')
  await selected.filter({ hasText: 'def username_message' }).waitFor()
  await root.getByRole('button', { name: 'Next explanation' }).click()
  await selected.filter({ hasText: 'Form.Missing' }).waitFor()
  const hash = new URL(page.url()).hash
  await page.goto(home.href)
  await page.evaluate(() => window.scrollTo(0, 0))
  await page.reload()
  await page.goto(home.href + hash)
  await selected.filter({ hasText: 'Form.Missing' }).waitFor()
  check(await root.evaluate(el => el.getBoundingClientRect().top < innerHeight), 'Deep link left the explorer off screen')
  await page.reload()
  await selected.filter({ hasText: 'Form.Missing' }).waitFor()
  check(await root.locator('.selected a').first().getAttribute('href') === hash, 'Lost the selected line on reload')
  await root.locator('.source-wrap').click()
  check(await root.locator('pre.wrapped').count() === 0, 'Could not disable line wrapping')
  for (const width of [375, 320]) {
    await page.setViewportSize({ width, height: 800 })
    await root.getByRole('button', { name: 'Files', exact: true }).click()
    await search.fill('main.bend')
    await root.locator('.source-results a').first().click()
    await selected.filter({ hasText: 'import Base' }).waitFor()
    check(!await search.isVisible(), 'Files still open after selection')
    check(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), 'Overflow at ' + width)
    await open('HTMX')
    await root.locator('.source-wrap').click()
    check(await root.locator('pre').evaluate(el => el.scrollWidth <= el.clientWidth + 1), 'Wrapped source overflow')
    await root.locator('.source-wrap').click()
  }
  if (failures.length) throw Error(failures.join('\n'))
  return 'PASS Journal explorer, feature notes, links, search, history and mobile layout'
}
