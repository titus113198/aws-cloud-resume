// Exercise the exact staged files with the production hostname but no network.
const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const {chromium} = require('playwright')
const output = path.resolve(process.argv.slice(2).find(arg => !arg.startsWith('--')) || 'dist')
const production = 'https://resume.greeneteck.com'
const withResume = process.argv.includes('--with-resume')
const linkOnly = process.argv.includes('--resume-link')
const resumePath = /^releases\/[a-f0-9]{20}\/Titus-Greene-Resume\.pdf$/

async function check(browser, mode, origin, status) {
  const dir = path.join(output, mode)
  const files = fs.readdirSync(dir, {recursive:true}).filter(file => {
    const stats = fs.lstatSync(path.join(dir, file))
    assert(!stats.isSymbolicLink())
    return stats.isFile()
  })
  for (const file of files) {
    if (withResume && resumePath.test(file)) continue
    assert.match(file, /^(index\.html|releases\/[a-f0-9]{20}\/(?:[\w-]+\.(?:js|css)|images\/[\w-]+\.webp|logos\/(?:aws\/)?[\w.-]+\.svg))$/)
    assert(!file.includes('preview-counter'))
  }
  assert.equal(files.filter(file => file.endsWith('/counter.js')).length, mode === 'live' ? 1 : 0)
  const page = await browser.newPage({offline:true, serviceWorkers:'block', reducedMotion:'reduce'})
  const errors = [], calls = [], loaded = new Set()
  page.setDefaultTimeout(4000)
  page.on('pageerror', e => errors.push(e.message))
  await page.route('**/*', async route => {
    const req = route.request()
    const url = new URL(req.url())
    const file = url.pathname.slice(1) || 'index.html'
    if (url.href === production + '/api/views') {
      calls.push(req)
      return route.fulfill({status, json:{views:12345}})
    }
    if (url.origin !== origin || !files.includes(file) || req.method() !== 'GET') {
      errors.push(req.url())
      return route.abort()
    }
    loaded.add(file)
    return route.fulfill({path:path.join(dir, file)})
  })
  await page.goto(origin + '/')
  await page.locator('img').evaluateAll(images => Promise.all(images.map(img => {
    img.loading = 'eager'
    return img.decode()
  })))
  const active = mode === 'live' && origin === production
  const expected = active ? (status === 200 ? '12,345' : 'Unavailable') : '—'
  await page.waitForFunction(text => document.querySelector('#count').textContent === text, expected)
  assert.equal(await page.locator('#counterLabel').innerText(), mode === 'live' ? 'Page views' : 'Page views paused')
  const download = page.locator('a[href*=".pdf"], a.resume')
  assert.equal(await download.count(), withResume || linkOnly ? 1 : 0)
  assert.equal(files.filter(file => resumePath.test(file)).length, withResume ? 1 : 0)
  if (withResume || linkOnly) {
    const href = await download.getAttribute('href')
    assert.match(href, resumePath)
    assert.equal(await download.getAttribute('download'), 'Titus-Greene-Resume.pdf')
    assert(!await download.getAttribute('target'))
    assert(files.includes(href.replace('Titus-Greene-Resume.pdf','images/avatar-glasses.webp')))
    if (withResume) assert.deepEqual(fs.readFileSync(path.join(dir, href)), fs.readFileSync(path.join(__dirname, '../portfolio-preview/TG-AWS.pdf')))
    assert(!loaded.has(href), 'PDF should load only when requested')
  }
  const external = page.locator('a[href^="https://"]')
  assert.equal(await external.count(), 7)
  assert(await external.evaluateAll(links => links.every(a => a.target === '_blank' && a.relList.contains('noopener') && a.relList.contains('noreferrer'))))
  assert.equal(await page.locator('a[href^="#"][target]').count(), 0)
  assert.equal(await page.evaluate(() => localStorage.getItem('greene:preview:views')), null)
  await page.locator('.meter').click()
  assert.match(await page.locator('.explain p').innerText(), /POST to \/api\/views/)
  assert.doesNotMatch(await page.locator('body').textContent(), /preview views|planned counter|this preview/i)
  assert.deepEqual(errors, [])
  assert.deepEqual(files.filter(file => !resumePath.test(file) && !loaded.has(file)), [])
  assert.equal(calls.length, active ? 1 : 0)
  for (const req of calls) {
    assert.equal(req.method(), 'POST')
    assert.equal(req.postData(), null)
    assert.equal(req.headers().origin, production)
    assert.equal(req.headers()['x-amz-content-sha256'], 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855')
  }
  console.log(mode, origin, 'mock', status, 'counter requests', calls.length, 'display', expected)
  await page.close()
}

async function run() {
  const browser = await chromium.launch()
  try {
    await check(browser, 'maintenance', production, 200)
    await check(browser, 'live', 'http://localhost:8348', 200)
    await check(browser, 'live', production, 200)
    await check(browser, 'live', production, 503)
  } finally {
    await browser.close()
  }
}
run().catch(error => { console.error(error); process.exitCode = 1 })
