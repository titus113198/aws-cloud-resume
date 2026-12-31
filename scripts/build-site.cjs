// Build both release modes from public web assets only. Never sync the checkout.
const fs = require('node:fs')
const path = require('node:path')
const {createHash} = require('node:crypto')
const root = path.join(__dirname, '..')
const preview = path.join(root, 'portfolio-preview')
// CI stages the link only. The protected publisher supplies the matching PDF.
const includeResume = process.argv.includes('--with-resume')
const linkOnly = process.argv.includes('--resume-link')
if (includeResume && linkOnly) throw new Error('Choose a single résumé mode')
const resumeFile = 'Titus-Greene-Resume.pdf'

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
  const download = /<a class="resume" href="TG-AWS\.pdf"[^>]*>[\s\S]*?<\/a>/
  if (!download.test(html)) throw new Error('Expected the résumé download link')
  const pdf = includeResume ? read(preview, 'TG-AWS.pdf') : null
  if (pdf && !pdf.subarray(0, 5).equals(Buffer.from('%PDF-'))) throw new Error('Invalid résumé PDF')
  const digest = pdf ? createHash('sha256').update(pdf).digest('hex') : process.env.RESUME_SHA256
  if (includeResume || linkOnly) {
    if (!/^[a-f0-9]{64}$/.test(digest || '')) throw new Error('Missing résumé checksum')
    html = html.replace('href="TG-AWS.pdf"', 'href="' + resumeFile + '"')
  } else {
    html = html.replace(download, '')
  }
  const references = /(?:href|src)="([\w-]+\.(?:css|js)|images\/[\w-]+\.webp|logos\/[\w-]+\.svg|Titus-Greene-Resume\.pdf)"/g
  for (const [,name] of html.matchAll(references)) {
    if (name !== resumeFile && !assets.has(name)) assets.set(name, read(preview, name))
  }
  if (/preview-counter|greene:preview|TG-AWS\.pdf/i.test(html) ||
      (!includeResume && !linkOnly && /\.pdf/i.test(html))) throw new Error('Private or preview reference')
  const hash = createHash('sha256').update(html)
  if (includeResume || linkOnly) hash.update(resumeFile).update(digest)
  for (const [name, bytes] of assets) hash.update(name).update(bytes)
  const prefix = 'releases/' + hash.digest('hex').slice(0, 20) + '/'
  html = html.replace(references, (tag, name) => tag.replace(name, prefix + name))

  const dir = path.join(output, mode)
  if (pdf) assets.set(resumeFile, pdf)
  for (const [name, bytes] of assets) {
    const dest = path.join(dir, prefix, name)
    fs.mkdirSync(path.dirname(dest), {recursive: true})
    fs.writeFileSync(dest, bytes, {flag: 'wx'})
  }
  fs.writeFileSync(path.join(dir, 'index.html'), html, {flag: 'wx'})
  console.log(mode, prefix, assets.size, 'assets')
}

const output = path.resolve(process.argv.slice(2).find(arg => !arg.startsWith('--')) || path.join(root, 'dist'))
// Require a new directory so stale artifacts can never be published by accident.
fs.mkdirSync(output)
for (const mode of ['maintenance', 'live']) build(mode, output)
