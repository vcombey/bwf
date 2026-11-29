// Run with playwright-cli run-code against the local BWF guide.
async page => {
  await page.emulateMedia({ reducedMotion: 'no-preference' })
  await page.goto(new URL('/#typedsql', page.url()).href)
  const demo = page.locator('.sql-demo')
  await demo.evaluate(el => el.scrollIntoView({ block: 'start' }))
  const code = demo.locator('pre code')
  const check = async swapped => {
    const sql = await code.textContent()
    const username = swapped ? 'following' : 'username'
    const following = swapped ? 'username' : 'following'
    if (!sql.includes('u.username AS "article.author.' + username + '"') ||
        !sql.includes(') AS "article.author.' + following + '"')) {
      throw Error('The two SQL aliases do not match the displayed build result')
    }
    const status = await demo.locator('.contract-status').innerText()
    if (status !== (swapped ? 'Build failed · aliases' : 'Type check succeeded')) throw Error(status)
  }
  await page.waitForSelector('.sql-demo[data-alias-swap]')
  await check(true)
  if (await demo.locator('.type-link').count() !== 2) throw Error('Both mismatched fields must be traced')
  await page.waitForSelector('.sql-demo:not([data-alias-swap])')
  await check(false)
}
