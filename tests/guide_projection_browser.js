// Run with playwright-cli run-code against the exported BWF landing page.
async page => {
  const { files } = await page.evaluate(async () => {
    const response = await fetch('static/singularity/journal.json')
    return response.json()
  })
  const compact = text => text.replace(/\s+/g, '')
  const types = files['Gen/Types.bend']
  await page.emulateMedia({ reducedMotion: 'no-preference' })
  await page.goto(page.url().split('#')[0] + '#typedsql')
  const demo = page.locator('.sql-demo')
  const fields = await demo.locator('.projection-field').evaluateAll(rows =>
    rows.map(row => [row.querySelector('dt').textContent, row.querySelector('dd').textContent]))
  if (!fields.length) throw Error('Missing projection fields')
  for (const [path, displayed] of fields) {
    let type = 'ArticleView'
    for (const field of path.split('.')) {
      const record = types.split('type ' + type + ' is Data:')[1]?.split('\n\n')[0]
      type = record?.match(new RegExp('\\b' + field + ': (\\w+)'))?.[1]
      if (!type) throw Error('Missing Journal field ' + path)
    }
    const expected = type === 'Bool' ? type : 'Gen.' + type
    if (displayed !== expected) throw Error(path + ' shows ' + displayed + ' instead of ' + expected)
  }
  await demo.evaluate(el => el.scrollIntoView({ block: 'start' }))
  const code = demo.locator('pre code')
  const check = async swapped => {
    const sql = await code.textContent()
    if (!swapped && !compact(files['routes/article/_slug/get.bend']).includes(compact(sql))) {
      throw Error('Landing query differs from the Journal article route')
    }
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
