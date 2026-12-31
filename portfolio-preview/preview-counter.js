// Only loaded by the local preview. Release builds omit this file.
document.querySelector('#counterLabel').textContent = 'Preview views'
document.querySelector('.meter').title = 'Preview views in this browser only'
const count = document.querySelector('#count')
try {
  const key = 'greene:preview:views'
  const previous = Number(localStorage.getItem(key))
  const views = Number.isSafeInteger(previous) && previous >= 0 ? previous + 1 : 1
  localStorage.setItem(key, String(views))
  count.textContent = views.toLocaleString('en-US')
} catch {
  document.querySelector('#counterLabel').textContent = 'Local counter unavailable'
}
