// Local preview only. Intercept requests before they reach the network.
const assert = require('node:assert/strict')
const fs = require('node:fs/promises')
const path = require('node:path')
const playwright = require('playwright')
const axe = require.resolve('axe-core/axe.min.js')
const origin = 'http://127.0.0.1:8347'
const sizes = [
  [320, 568], [360, 800], [375, 667], [390, 844], [430, 932],
  [568, 320], [768, 1024], [800, 900], [801, 900], [844, 390],
  [900, 768], [901, 768], [1024, 768], [1280, 720], [1440, 900]
]

async function scan(page, label) {
  const violations = await page.evaluate(async () => {
    const { violations } = await axe.run(document, {
      runOnly: { type: 'tag', values: [
        'wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa', 'best-practice'
      ] }
    })
    return violations.map(v => [v.id, v.nodes.map(n => n.target), v.nodes[0].failureSummary])
  })
  assert.deepEqual(violations, [], label + ' ' + JSON.stringify(violations))
}

async function test(engine) {
  const browser = await playwright[engine].launch({timeout: 30000})
  console.log(engine, browser.version())
  try {
    const page = await browser.newPage({
      reducedMotion: 'reduce', colorScheme: 'light', hasTouch: true, serviceWorkers: 'block'
    })
    page.setDefaultTimeout(5000)
    const errors = []
    const assets = new Map()
    page.on('pageerror', error => errors.push(error.message))
    await page.route('**/*', async route => {
      const url = new URL(route.request().url())
      if (url.origin !== origin || !/^\/portfolio-preview\/[\w./-]+\.(html|css|js|svg|webp)$/.test(url.pathname)) {
        errors.push('Unexpected request ' + url.pathname)
        return route.abort()
      }
      const file = path.join(__dirname, '..', url.pathname)
      assets.set(url.pathname, (await fs.stat(file)).size)
      await route.fulfill({path: file})
    })
    await page.addInitScript({path: axe})
    await page.goto(origin + '/portfolio-preview/index.html')
    const at = selector => page.locator(selector)
    const external = at('a[href^="https://"]')
    assert.equal(await external.count(), 7)
    assert(await external.evaluateAll(links => links.every(a =>
      a.target === '_blank' && a.relList.contains('noopener') &&
      a.relList.contains('noreferrer') && a.getAttribute('aria-describedby') === 'new-tab')))
    assert.equal(await at('a[href^="#"][target]').count(), 0)
    assert.equal(await at('a[download]').getAttribute('href'), 'TG-AWS.pdf')
    assert.equal(await at('a[download]').getAttribute('download'), 'Titus-Greene-Resume.pdf')
    assert.equal(await at('#about img').getAttribute('src'), 'images/avatar-glasses.webp')
    const key = k => page.keyboard.press(k)
    const focused = selector => at(selector).evaluate(el => el === document.activeElement)
    const size = (width, height) => page.setViewportSize({width, height})
    for (const [w,h] of sizes) {
      await size(w,h)
      const problems = await page.evaluate(() => {
        const issues = []
        if (document.documentElement.scrollWidth > innerWidth) issues.push('page overflow')
        for (const el of document.querySelectorAll('a,button,.credentials li,.labs section,header,h1')) {
          const box = el.getBoundingClientRect()
          if (!box.width) continue
          if (box.x < -1 || box.right > innerWidth + 1) issues.push(el.outerHTML.slice(0,70))
          if (el.matches('.labs section,.credentials li') && el.scrollWidth > el.clientWidth+1)
            issues.push('clipped ' + el.innerText.slice(0,35))
        }
        return issues
      })
      assert.deepEqual(problems, [], w + 'px ' + problems)
      assert.equal(await at('#menu').isVisible(), w <= 900)
      assert.equal(await at('nav').isVisible(), w > 900)
    }
    await at('img').evaluateAll(imgs => Promise.all(imgs.map(img => {
      img.loading = 'eager'
      return img.decode()
    })))
    const bytes = [...assets.values()].reduce((sum, size) => sum + size, 0)
    assert(bytes < 300_000, 'Preview exceeds its 300 KB resource budget: ' + bytes)
    console.log(engine, bytes, 'unique asset bytes including all lazy images')
    console.log(engine, sizes.length, 'layouts and images passed')
    for (const [w,h] of [[320,568],[1440,900]]) {
      await size(w,h)
      await page.evaluate(() => scrollTo(0,0))
      await scan(page, w+' light')
      await at('#theme').tap()
      assert.equal(await at('html').getAttribute('data-theme'),'dark')
      assert.match(await at('.hero canvas').getAttribute('aria-label'), /Moonlit/)
      await scan(page, w+' dark')
      await at('.study-links button').focus()
      await key('Enter')
      assert(await focused('dialog button'))
      await scan(page, w+' dialog')
      await key('Escape')
      assert(await focused('.study-links button'))
      await at('#theme').tap()
    }
    console.log(engine, 'theme, dialog and axe checks passed')
    await size(390,844)
    await at('.skip').focus()
    await key('Enter')
    assert(await focused('#main'))
    await at('#menu').focus()
    await key('Enter')
    assert(await focused('nav a:first-child'))
    await key(engine === 'webkit' ? 'Alt+Tab' : 'Tab')
    assert(await focused('nav a:nth-child(2)'))
    await key('Escape')
    assert(await focused('#menu'))
    assert(await at('nav').isHidden())
    await at('#menu').tap()
    await scan(page,'mobile menu')
    await size(568,320)
    await at('nav a:last-child').tap()
    await page.waitForURL('**/index.html#certs')
    assert(await at('nav').isHidden())
    const top = await at('#certs').evaluate(el => el.getBoundingClientRect().top)
    assert(top >= (await at('header').boundingBox()).height - 1 && top < 160, 'anchor '+top)
    await size(390,844)
    await at('#menu').tap()
    await size(1024,768)
    await page.waitForSelector('#menu[aria-expanded=false]', {state:'attached'})
    await size(390,844)
    await at('.meter').tap()
    assert(await at('.path button[aria-pressed=true]').innerText().then(s=>s.includes('JavaScript')))
    for (const button of await at('.path button').all()) {
      await button.tap()
      assert.equal(await button.getAttribute('aria-pressed'),'true')
      assert((await at('.explain h4').innerText()).startsWith((await button.innerText()).split('\n')[0]))
    }
    await at('#trace').tap()
    assert.match(await at('#trace').innerText(), /Stop/)
    await page.waitForSelector('.path button:nth-child(2)[aria-pressed=true]',{timeout:7000})
    await at('#trace').tap()
    assert.match(await at('#trace').innerText(), /Trace/)
    for (const lab of await at('.labs section').all()) {
      for (const [i,button] of (await lab.locator('button').all()).entries()) {
        await button.focus()
        await key('Space')
        assert.equal(await lab.locator('[aria-pressed=true]').count(),1)
        assert(await lab.locator('.lab-notes p').nth(i).isVisible())
      }
    }
    await at('#theme').tap()
    const views = Number(await at('#count').innerText())
    await page.reload()
    assert.equal(await at('html').getAttribute('data-theme'),'dark')
    assert.equal(Number(await at('#count').innerText()),views+1)
    console.log(engine, 'navigation, walkthrough, project controls and persistence passed')
    await page.evaluate(() => scrollTo(0,0))
    const frame = () => at('.hero canvas').evaluate(c => c.toDataURL())
    const still = async () => {
      const initial = await frame()
      await page.waitForTimeout(550)
      assert(initial === await frame(), 'expected the island to stay still')
    }
    assert(await at('#motion').isHidden())
    await still()
    await page.emulateMedia({reducedMotion:'no-preference'})
    await at('#motion').waitFor()
    const initial = await frame()
    await page.waitForFunction(url => document.querySelector('.hero canvas').toDataURL() !== url, initial)
    await at('#motion').focus()
    await key('Space')
    assert.match(await at('#motion').getAttribute('aria-label'), /Resume/)
    await still()
    await key('Enter')
    assert.match(await at('#motion').getAttribute('aria-label'), /Pause/)
    await scan(page,'animation enabled')
    await at('#certs').scrollIntoViewIfNeeded()
    // Allow the observer to receive the intersection change before sampling.
    await page.waitForTimeout(250)
    await still()
    await page.evaluate(() => scrollTo(0,0))
    const offscreenFrame = await frame()
    await page.waitForFunction(url => document.querySelector('.hero canvas').toDataURL() !== url, offscreenFrame)
    await page.addInitScript(() => {
      Object.defineProperty(window, 'localStorage', {get() { throw new Error('Storage blocked') }})
    })
    await page.reload()
    assert.match(await at('#counterLabel').innerText(),/unavailable/)
    await at('#theme').tap()
    assert.equal(await at('html').getAttribute('data-theme'),'dark')
    assert.deepEqual(errors,[])
    console.log(engine, 'motion preferences, pause and blocked storage passed')
  } finally {
    await browser.close()
  }
}

const engines = process.argv.slice(2)
Promise.allSettled((engines.length ? engines : ['chromium','webkit','firefox']).map(test)).then(results => {
  for (const result of results) if (result.status === 'rejected') {
    console.error(result.reason.stack)
    process.exitCode = 1
  }
})
