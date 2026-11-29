// Run with playwright-cli run-code against the local guide.
async page => {
  await page.emulateMedia({ reducedMotion: 'no-preference' })
  await page.goto(new URL('/#auto-refresh', page.url()).href)
  const demo = page.locator('.refresh-demo')
  await demo.locator('figure').evaluate(figure => figure.scrollIntoView({ block: 'center' }))
  await page.locator('.refresh-demo[data-playing]').waitFor()
  await page.evaluate(() => document.fonts.ready)
  await demo.evaluate(demo => {
    const animations = demo.getAnimations({ subtree: true })
    for (const time of [0, 1100, 1500, 2580, 3150, 4000]) {
      for (const animation of animations) { animation.pause(); animation.currentTime = time }
      const offsets = Array.from(demo.querySelectorAll('.collab-cursor'), cursor => {
        const r = cursor.getBoundingClientRect()
        const label = cursor.firstElementChild.getBoundingClientRect()
        const tab = cursor.closest('.collab-window').getBoundingClientRect()
        if (label.left <= r.right || label.top <= r.top || label.right > tab.right || label.bottom > tab.bottom) {
          throw Error(cursor.textContent + ' tag overlaps the pointer or leaves the tab at ' + time + 'ms')
        }
        return [label.left - r.right, label.top - r.top]
      })
      if (offsets[0].some((n, i) => Math.abs(n - offsets[1][i]) > .05)) throw Error('The two labels have different offsets')
    }
  })
}
