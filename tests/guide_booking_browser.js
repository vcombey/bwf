// Run with playwright-cli run-code against the local guide.
async page => {
  await page.emulateMedia({ reducedMotion: 'reduce' })
  await page.goto(new URL('/#proofs', page.url()).href)
  const card = page.locator('.proof-example')
  const law = await card.locator('.booking-law').textContent()
  if (!law.includes('for left: Nat\n  {book(1n+left) == Booked{left} : Booking}')) {
    throw Error('The displayed law lost its premise or conclusion')
  }
  const check = async (returned, remaining) => {
    const code = await card.getByLabel('Booking implementation').textContent()
    if (!code.includes('case 0n: SoldOut{}\n    case 1n+left: Booked{' + returned + '}')) {
      throw Error('The displayed booking branches do not match the verdict')
    }
    if (await card.locator('.booking-balance strong').innerText() !== remaining + ' left') {
      throw Error('Incorrect remaining seat count')
    }
  }
  await check('left', 0)
  await card.evaluate(el => el.scrollIntoView({ block: 'center' }))
  await page.emulateMedia({ reducedMotion: 'no-preference' })
  await card.getByText('Proof failed', { exact: true }).waitFor()
  await check('1n+left', 1)
  if (await card.locator('.booking-law').textContent() !== law) throw Error('The booking law changed')
  await card.getByText('Proof passed', { exact: true }).waitFor()
  await check('left', 0)
}
