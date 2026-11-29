// Run with playwright-cli run-code against the local guide.
async page => {
  await page.emulateMedia({ reducedMotion: 'reduce' })
  await page.goto(new URL('/#proofs', page.url()).href)
  const card = page.locator('.proof-example')
  const law = card.getByLabel('Journal slug law')
  const statement = await law.textContent()
  if (!statement.includes('for left: Api.ArticleSlug') || !statement.includes('for right: Api.ArticleSlug') ||
      !statement.includes('{slug_text(left) == slug_text(right) : String}')) {
    throw Error('Missing universal slug law')
  }
  const order = await card.locator('pre').evaluateAll(nodes => nodes.map(node => node.getAttribute('aria-label')))
  if (order.join('|') !== 'Article slug encoder|Journal slug law|Journal slug proof') throw Error('Wrong source order')
  if (await card.locator('table').count()) throw Error('Unexpected slug examples')
  const check = async mismatch => {
    const encoder = await card.getByLabel('Article slug encoder').textContent()
    const expression = mismatch ? 'String.take(value, 5n)' : 'Url.string(value)'
    if (!encoder.endsWith(expression)) throw Error('Wrong encoder implementation')
    if (!await card.getByLabel('Journal slug proof').isVisible()) throw Error('Proof source is hidden')
    if (await law.textContent() !== statement) throw Error('The law changed with the encoder')
  }
  await check(false)
  await card.evaluate(el => el.scrollIntoView({ block: 'center' }))
  await page.emulateMedia({ reducedMotion: 'no-preference' })
  await card.getByText('Proof failed', { exact: true }).waitFor()
  await check(true)
  await card.getByText('Proof passed', { exact: true }).waitFor()
  await check(false)
}
