// Build both release modes from public web assets only. Never sync the checkout.
const fs = require('node:fs')
const path = require('node:path')
const {createHash} = require('node:crypto')
const root = path.join(__dirname, '..')
const preview = path.join(root, 'portfolio-preview')

function read(base, name) {
  let file = base
  for (const part of name.split('/')) {
    file = path.join(file, part)
    if (fs.lstatSync(file).isSymbolicLink()) throw new Error('Symlink in release input: ' + file)
  }
  return fs.readFileSync(file)
}

function build(mode, output) {
  const assets = new Map()
  let html = read(preview, 'index.html').toString()
  const localScript = '<script defer src="preview-counter.js"></script>'
  if (!html.includes(localScript)) throw new Error('Missing preview counter script')
  if (mode === 'live') {
    html = html.replace(localScript, '<script defer src="counter.js"></script>')
    assets.set('counter.js', read(root, 'Resume_Project/counter.js'))
  } else {
    html = html.replace(localScript, '').replace('>Page views</span>', '>Page views paused</span>')
  }

  // The walkthrough loads these logos relative to portfolio.js.
  for (const [,logo] of read(preview, 'portfolio.js').toString().matchAll(/'(logos\/(?:aws\/)?[\w.-]+\.svg)'/g)) {
    assets.set(logo, read(preview, logo))
  }
  const references = /(?:href|src)="([\w-]+\.(?:css|js)|images\/[\w-]+\.webp|logos\/[\w-]+\.svg)"/g
  for (const [,name] of html.matchAll(references)) {
    if (!assets.has(name)) assets.set(name, read(preview, name))
  }
  if (/preview-counter|\.pdf|greene:preview/i.test(html)) throw new Error('Private or preview reference')
  const hash = createHash('sha256').update(html)
  for (const [name, bytes] of assets) hash.update(name).update(bytes)
  const prefix = 'releases/' + hash.digest('hex').slice(0, 20) + '/'
  html = html.replace(references, (tag, name) => tag.replace(name, prefix + name))

  const dir = path.join(output, mode)
  for (const [name, bytes] of assets) {
    const dest = path.join(dir, prefix, name)
    fs.mkdirSync(path.dirname(dest), {recursive: true})
    fs.writeFileSync(dest, bytes, {flag: 'wx'})
  }
  fs.writeFileSync(path.join(dir, 'index.html'), html, {flag: 'wx'})
  console.log(mode, prefix, assets.size, 'assets')
}

const output = path.resolve(process.argv[2] || path.join(root, 'dist'))
// Require a new directory so stale artifacts can never be published by accident.
fs.mkdirSync(output)
for (const mode of ['maintenance', 'live']) build(mode, output)
