(() => {
  const root = document.documentElement
  const toggle = document.querySelector('#theme')
  const system = matchMedia('(prefers-color-scheme: dark)')
  function setTheme(dark) {
    root.dataset.theme = dark ? 'dark' : 'light'
    toggle.setAttribute('aria-pressed', String(dark))
    toggle.title = dark ? 'Switch to light mode' : 'Switch to dark mode'
  }
  setTheme(root.dataset.theme === 'dark')
  toggle.onclick = () => {
    setTheme(root.dataset.theme !== 'dark')
    themePreference = root.dataset.theme
    try { localStorage.setItem('greene:theme', themePreference) } catch {}
  }
  system.addEventListener('change', e => {
    if (!themePreference) setTheme(e.matches)
  })

  const menu = document.querySelector('#menu')
  const nav = document.querySelector('#navigation')
  const open = () => menu.getAttribute('aria-expanded') === 'true'
  const close = () => menu.setAttribute('aria-expanded', 'false')
  menu.onclick = event => {
    menu.setAttribute('aria-expanded', String(!open()))
    if (open() && event.detail === 0) nav.querySelector('a').focus()
  }
  document.addEventListener('click', e => {
    if (!menu.contains(e.target)) close()
  })
  document.addEventListener('focusin', e => {
    if (!nav.contains(e.target) && e.target !== menu) close()
  })
  document.addEventListener('keydown', e => {
    if (e.key === 'Escape' && open()) {
      close()
      menu.focus()
    }
  })
  matchMedia('(max-width: 900px)').addEventListener('change', close)

  const back = document.querySelector('#to-top')
  const updateBack = () => { back.hidden = window.scrollY < window.innerHeight }
  window.addEventListener('scroll', updateBack, { passive: true })
  updateBack()
})()
