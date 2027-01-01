// Regenerate website images from the original artwork. Run with Node and sharp.
const fs = require('node:fs/promises')
const path = require('node:path')
const sharp = require('sharp')

const root = path.join(__dirname, '..')
const site = path.join(root, 'website')
const output = path.join(site, 'images')

async function generate() {
  await fs.mkdir(output, {recursive: true})
  // Keep the full composition. The circular portrait is cropped by CSS.
  await sharp(path.join(site, 'avatar-glasses.jpg'))
    .resize({height: 264, withoutEnlargement: true})
    .webp({quality: 86, effort: 6})
    .toFile(path.join(output, 'avatar-glasses.webp'))

  const badges = path.join(site, 'badges')
  for (const filename of await fs.readdir(badges)) {
    if (!filename.endsWith('.png')) continue
    const name = path.basename(filename, '.png')
    const source = path.join(badges, filename)
    // Allow for high-density screens and the larger Nutanix badge treatment.
    const size = name.endsWith('-mci') ? 240 : 192
    await sharp(source)
      .resize({width: size, height: size, fit: 'inside', withoutEnlargement: true})
      .webp({quality: 90, effort: 6, smartSubsample: true})
      .toFile(path.join(output, name + '.webp'))
  }
}

generate().catch(error => {
  console.error(error)
  process.exitCode = 1
})
