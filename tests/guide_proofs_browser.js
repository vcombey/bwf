// Run with playwright-cli run-code against the local guide.
async page => {
  const examples = [
    {
      card: 'Invalid drafts never reach the database',
      labels: ['Article publication controller', 'Draft publication law'],
      law: 'invalid_draft_cannot_publish',
      valid: 'Draft.prepare(input)',
      invalid: 'Some{input}',
    },
    {
      card: 'Passwords need at least eight characters',
      labels: ['Password schema', 'Generated password type', 'Password length law'],
      law: 'password_requires_eight_characters',
      valid: '8',
      invalid: '6',
    },
  ]
  await page.setViewportSize({ width: 1280, height: 900 })
  await page.emulateMedia({ reducedMotion: 'reduce' })
  await page.clock.install()
  await page.goto(page.url().split('#')[0] + '#proofs')

  for (const example of examples) {
    const card = page.getByRole('article', { name: example.card })
    const implementation = card.getByLabel(example.labels[0])
    const law = card.getByLabel(example.labels.at(-1))
    const order = await card.locator('pre').evaluateAll(nodes => nodes.map(node => node.getAttribute('aria-label')))
    if (order.join('|') !== example.labels.join('|')) throw Error(`Wrong source order for ${example.law}`)
    const statement = await law.textContent()
    if (!statement.startsWith(`law ${example.law}:`)) throw Error(`Missing declaration for ${example.law}`)
    const check = async (value, status) => {
      await card.getByText(status, { exact: true }).waitFor({ timeout: 8000 })
      if (await implementation.locator('.proof-value').textContent() !== value) throw Error(`Wrong edit for ${example.law}`)
      if (await law.textContent() !== statement) throw Error(`The law changed during the animation for ${example.law}`)
    }

    const playing = card.and(page.locator('[data-playing]'))
    const duration = Number(await card.getAttribute('data-animation-duration'))
    await page.emulateMedia({ reducedMotion: 'reduce' })
    await playing.waitFor({ state: 'detached' })
    await card.scrollIntoViewIfNeeded()
    await check(example.valid, 'Proof passed')
    await page.emulateMedia({ reducedMotion: 'no-preference' })
    await playing.waitFor()
    await page.clock.fastForward(duration)
    await check(example.invalid, 'Proof failed')
    await page.clock.fastForward(duration)
    await check(example.valid, 'Proof passed')
  }

  await page.emulateMedia({ reducedMotion: 'reduce' })
  await page.setViewportSize({ width: 375, height: 760 })
  const cards = page.locator('#proofs article')
  const [first, second] = await Promise.all([cards.nth(0).boundingBox(), cards.nth(1).boundingBox()])
  if (!first || !second || second.y < first.y + first.height || second.x + second.width > 375) {
    throw Error('Proof examples do not fit in one column on mobile')
  }
}
