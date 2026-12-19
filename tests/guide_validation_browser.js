// Run against the static landing at its deployment base path.
async page => {
  const home = new URL(page.url())
  const check = (condition, message) => { if (!condition) throw Error(message) }
  const failures = []
  page.on('pageerror', error => failures.push(error.message))
  page.on('request', request => {
    if (request.method() === 'POST') failures.push('A static example sent a POST')
  })
  await page.emulateMedia({ reducedMotion: 'reduce' })
  check(await page.locator('section#validation').count() === 0, 'Unexpected standalone validation section')
  const demo = page.locator('#openapi .openapi-demo')
  const spec = await page.evaluate(async () => {
    const response = await fetch(new URL('openapi-preview/', location.href))
    const doc = new DOMParser().parseFromString(await response.text(), 'text/html')
    return JSON.parse(doc.querySelector('#swagger-ui').dataset.openapi)
  })
  const { minLength, maxLength } = spec.components.schemas.NewPassword
  const controller = await demo.getByLabel('Generated Bend type and article controller').textContent()
  check(controller.includes('import ../../Gen/Types.bend as Gen') && controller.includes('Gen.ArticleForm'),
    'Missing generated module import on the landing page')
  const schema = await demo.getByLabel('OpenAPI form schema').textContent()
  for (const [name, field] of Object.entries(spec.components.schemas.ArticleForm.properties)) {
    const line = schema.split('\n').find(line => line.trimStart().startsWith(name + ':'))
    const type = 'ArticleForm' + name[0].toUpperCase() + name.slice(1)
    check(line && ['minLength', 'maxLength'].every(key => field[key] === undefined || line.includes(key + ': ' + field[key])),
      'Article constraint differs from Journal for ' + name)
    check(controller.includes(name + ': ' + (name === 'tags' ? 'Maybe<&2, ' + type + '>' : type)),
      'Missing refined article field ' + name)
  }
  const yaml = demo.getByLabel('OpenAPI password schema')
  const bend = demo.getByLabel('Generated Bend password type')
  const source = await yaml.textContent()
  const generated = (await bend.textContent()).replace(/\s+/g, ' ')
  check(source.includes('NewPassword:') && source.includes('minLength: ' + minLength) &&
    source.includes('maxLength: ' + maxLength), 'Password limits differ from Journal')
  check(generated.includes('Nat.is_ge(String.length(value), ' + minLength + 'n) && Nat.is_le(String.length(value), ' + maxLength + 'n)'),
    'Generated predicate differs from OpenAPI')
  check(generated.includes('type NewPassword is Data: NewPassword{value: String, -proof: Url.Proof(valid_NewPassword(value))}'),
    'Missing proof for the password value')
  for (const width of [1280, 375]) {
    await page.setViewportSize({ width, height: 820 })
    for (const snippet of [yaml, bend]) {
      check(await snippet.isVisible(), 'Missing password example at width ' + width)
      check(await snippet.evaluate(el => el.scrollWidth <= el.clientWidth), 'Code overflows at width ' + width)
    }
  }
  for (const prefix of ['', 'fr/']) {
    await page.goto(new URL(prefix + 'chapitres/architecture/', home).href)
    const modules = await page.locator('#boundaries').innerText()
    for (const name of ['Gen/Types.bend', 'Gen/Routes.bend', 'Gen/Messages.bend', 'Gen/Db.openapi.yaml', 'Gen/']) {
      check(modules.includes(name), 'Missing ' + name + ' in ' + prefix + 'architecture')
    }
    await page.goto(new URL(prefix + 'chapitres/formulaires/', home).href)
    const forms = await page.locator('main #schema').innerText()
    for (const label of ['AccountUsername', 'Email', 'SettingsForm', 'None{}', 'Some{secret}']) {
      check(forms.includes(label), 'Missing shared form example ' + label + ' in ' + prefix + 'forms')
    }
    const row = await page.locator('main tr').filter({ hasText: /validate (and|et) action/ }).innerText()
    check(row.includes('200') && row.includes('422') && !row.includes('x-bwf-'),
      'Live validation should follow from the HTML responses in ' + prefix + 'forms')
  }
  await page.goto(new URL('chapitres/validation/', home).href)
  const live = await page.locator('main').innerText()
  check(live.includes('Gen.fields_Register') && live.includes('hx-select') &&
    live.includes('GenMessages.Message') && live.includes('GenMessages.Locale') && !live.includes('def view(') && !live.includes('Form.Flow') && !live.includes('CreateAccount'), 'Outdated registration controller')
  const sections = () => page.locator('main section[id]').evaluateAll(nodes => nodes.map(n => n.id))
  const ids = await sections()
  for (const id of ['contract', 'generated', 'requests', 'attaching', 'messages', 'rendering', 'proofs']) {
    check(ids.includes(id), 'Missing validation section ' + id)
  }
  await page.goto(new URL('chapitres/validation/#generated', home).href)
  await page.locator('.guide-language').click()
  await page.waitForURL(new URL('fr/chapitres/validation/#generated', home).href)
  check(JSON.stringify(await sections()) === JSON.stringify(ids), 'Different sections in French')
  check((await page.locator('#generated').innerText()).includes('Gen.make_NewPassword'), 'Missing constructor')
  await page.locator('#requests a[href*="htmx"]').click()
  await page.waitForURL(new URL('fr/chapitres/htmx/#validation', home).href)
  check((await page.locator('main #validation').innerText()).includes('username,email'), 'Missing group')
  await page.goBack()
  await page.waitForURL(new URL('fr/chapitres/validation/#generated', home).href)
  await page.locator('main #generated').waitFor()
  check(!failures.length, failures.join('\n'))
}
