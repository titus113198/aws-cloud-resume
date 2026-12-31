document.querySelectorAll('.labs section').forEach(section => {
  const buttons = [...section.querySelectorAll('[role=group] button')]
  const notes = section.querySelectorAll('.lab-notes p')
  function select(active) {
    buttons.forEach((button, index) => {
      button.setAttribute('aria-pressed', button === active)
      notes[index].hidden = button !== active
    })
  }
  buttons.forEach(button => button.addEventListener('click', () => select(button)))
  select(section.querySelector('[aria-pressed=true]'))
})
