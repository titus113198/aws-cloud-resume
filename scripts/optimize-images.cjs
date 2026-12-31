// Regenerate preview images from the original artwork. Run with Node and sharp.
const fs = require('node:fs/promises')
const path = require('node:path')
const sharp = require('sharp')

const root = path.join(__dirname, '..')
const preview = path.join(root, 'portfolio-preview')
const originals = path.join(root, 'Resume_Project/assets')
const output = path.join(preview, 'images')
const sharedBadges = {
  security: 'CompTIA_Security_2Bce.png',
  az104: 'Azure-az-104.png',
  'aws-architect': 'AWS-SolArchitect-Associate.png',
  'azure-architect': 'azure-solutions-architect-expert-600x600.png'
}

async function generate() {
  await fs.mkdir(output, {recursive: true})
  // Keep the full composition. The circular portrait is cropped by CSS.
  await sharp(path.join(preview, 'avatar-glasses.jpg'))
    .resize({height: 264, withoutEnlargement: true})
    .webp({quality: 86, effort: 6})
    .toFile(path.join(output, 'avatar-glasses.webp'))

  const badges = path.join(preview, 'badges')
  const sources = new Map()
  for (const file of await fs.readdir(badges)) {
    if (file.endsWith('.png')) sources.set(path.basename(file, '.png'), path.join(badges, file))
  }
  for (const [name, file] of Object.entries(sharedBadges)) {
    sources.set(name, path.join(originals, 'certifications', file))
  }
  for (const [name, source] of sources) {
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
