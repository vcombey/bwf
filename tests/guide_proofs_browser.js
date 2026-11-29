// Run with playwright-cli run-code against the local guide.
async page => {
  const examples = [
    {
      card: 'Invalid drafts never reach the database',
      labels: ['Article publication controller', 'Draft publication law', 'Draft publication proof'],
      law: 'invalid_draft_cannot_publish',
      valid: 'Draft.prepare(input)',
      invalid: 'Some{input}',
    },
    {
      card: 'Passwords need at least eight characters',
      labels: ['Password validator', 'Password length law', 'Password length proof'],
      law: 'password_requires_eight_characters',
      valid: '8n',
      invalid: '6n',
    },
  ]
  await page.setViewportSize({ width: 1280, height: 900 })
  await page.emulateMedia({ reducedMotion: 'reduce' })
  await page.clock.install()
  await page.goto(page.url().split('#')[0] + '#proofs')

  for (const example of examples) {
    const card = page.getByRole('article', { name: example.card })
    const [implementation, law, proof] = example.labels.map(label => card.getByLabel(label))
    const order = await card.locator('pre').evaluateAll(nodes => nodes.map(node => node.getAttribute('aria-label')))
    if (order.join('|') !== example.labels.join('|')) throw Error(`Wrong source order for ${example.law}`)
    const statement = await law.textContent()
    const witness = await proof.textContent()
    if (!statement.startsWith(`law ${example.law}:`) || !witness.startsWith(`def Laws.${example.law}(`)) {
      throw Error(`Missing declaration or proof for ${example.law}`)
    }
    const check = async (value, status) => {
      await card.getByText(status, { exact: true }).waitFor({ timeout: 8000 })
      if (await implementation.locator('.proof-value').textContent() !== value) throw Error(`Wrong edit for ${example.law}`)
      if (await law.textContent() !== statement || await proof.textContent() !== witness) {
        throw Error(`The law or proof changed during the animation for ${example.law}`)
      }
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
