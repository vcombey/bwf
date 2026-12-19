// Run with playwright-cli run-code on the exported landing or the local guide.
async page => {
  await page.emulateMedia({ reducedMotion: 'no-preference' })
  const demo = page.locator('.openapi-demo')
  const spec = await page.evaluate(async () => {
    const response = await fetch(new URL('openapi-preview', location.href))
    const doc = new DOMParser().parseFromString(await response.text(), 'text/html')
    return JSON.parse(doc.querySelector('#swagger-ui').dataset.openapi)
  })
  const operation = spec.paths['/articles'].post
  const body = spec.components.requestBodies.ArticleForm.content['application/x-www-form-urlencoded']
  const schema = spec.components.schemas.ArticleForm
  const card = demo.getByRole('article', { name: 'MCP' })
  const call = JSON.parse(await card.locator('code').last().textContent())
  if (!(await card.textContent()).includes('Gen.McpCreateArticle') || call.method !== 'tools/call' || call.params.name !== operation.operationId ||
      JSON.stringify(call.params.arguments.body) !== JSON.stringify(body.example)) {
    throw Error('The MCP call must use the operation and request example shown in Swagger')
  }

  for (const width of [1440, 768, 390]) {
    await page.setViewportSize({ width, height: 900 })
    await card.scrollIntoViewIfNeeded()
    await page.locator('.openapi-demo[data-playing]').waitFor()
    const source = demo.locator('[data-link-source="operation"]')
    if (await source.textContent() !== operation.operationId) throw Error('Wrong source operation')
    for (const field of schema.required) {
      if (await card.locator('[data-link="' + field + '"]').count() !== 1) throw Error('Missing trace for ' + field)
    }
    await page.waitForFunction(() => {
      const demo = document.querySelector('.openapi-demo')
      const target = demo.querySelector('article [data-link="operation"]').getBoundingClientRect()
      const svg = demo.querySelector('.type-links')
      return [...svg.querySelectorAll('.type-link-head')].some(head => {
        const tip = head.points[0]?.matrixTransform(svg.getScreenCTM())
        return tip && tip.x >= target.left - 6 && tip.x <= target.right + 6 &&
          tip.y >= target.top - 6 && tip.y <= target.bottom + 6 &&
          getComputedStyle(head.parentNode).animationName === 'trace-edge'
      })
    })
  }
}
