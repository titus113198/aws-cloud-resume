// Only the production site records visits. Leave local previews isolated.
;(async () => {
  const total = document.getElementById('count') || document.getElementById('result')
  if (!total || location.origin !== 'https://resume.greeneteck.com') return
  const controller = new AbortController()
  const timer = setTimeout(() => controller.abort(), 5000)
  try {
    // CloudFront signs the empty POST for the Lambda URL. This is the public
    // SHA-256 digest of an empty payload, never a credential.
    const response = await fetch('/api/views', {
      method: 'POST',
      headers: {'x-amz-content-sha256': 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855'},
      cache: 'no-store',
      mode: 'same-origin',
      credentials: 'omit',
      redirect: 'error',
      signal: controller.signal
    })
    if (!response.ok) throw new Error('Counter unavailable')
    const {views} = await response.json()
    if (!Number.isSafeInteger(views) || views < 1) throw new Error('Invalid total')
    total.textContent = views.toLocaleString('en-US')
  } catch {
    // A timed-out write may already have succeeded. Don't retry it.
    total.textContent = 'Unavailable'
  } finally {
    clearTimeout(timer)
  }
})()
