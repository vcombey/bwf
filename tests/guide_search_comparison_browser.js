// Run with playwright-cli run-code against the BWF landing page.
async page => {
  await page.emulateMedia({ reducedMotion: 'reduce' })
  await page.goto(page.url().split('#')[0] + '#htmx')
  const slider = page.getByRole('slider', { name: 'Code comparison divider' })

  async function checkEndpoint(value) {
    const layout = await slider.evaluate(handle => {
      const surface = handle.parentElement
      const right = surface.querySelector('.search-comparison-right')
      const left = surface.querySelector('.search-comparison-left')
      const grip = handle.querySelector('span').getBoundingClientRect()
      const bounds = surface.getBoundingClientRect()
      return {
        seam: right.getBoundingClientRect().left,
        center: (grip.left + grip.right) / 2,
        clearance: Math.min(grip.left - bounds.left, bounds.right - grip.right),
        collapsed: left.inert ? '0' : right.inert ? '100' : null,
      }
    })
    if (await slider.getAttribute('aria-valuenow') !== value || layout.collapsed !== value) {
      throw new Error('Comparison did not reach ' + value + '%')
    }
    if (Math.abs(layout.center - layout.seam) > 1 || layout.clearance < 6) {
      throw new Error('Handle is offset or clipped at ' + value + '%: ' + JSON.stringify(layout))
    }
  }

  for (const width of [1280, 375]) {
    await page.setViewportSize({ width, height: 900 })
    await slider.scrollIntoViewIfNeeded()
    await slider.press('Home')
    await checkEndpoint('0')
    await slider.press('End')
    await checkEndpoint('100')
    const handle = await slider.boundingBox()
    await page.mouse.move(handle.x + handle.width / 2, handle.y + handle.height / 2)
    await page.mouse.down()
    await page.mouse.move(0, handle.y + handle.height / 2, { steps: 8 })
    await page.mouse.up()
    await checkEndpoint('0')
  }
  return 'PASS comparison handle aligns at both endpoints on desktop and mobile'
}
