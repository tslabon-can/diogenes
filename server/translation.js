// Links the translation panel to the lines of the text beside it.
window.addEventListener('load', function () {
  const panel = document.getElementById('translation')
  if (!panel) return
  const editions = [...panel.querySelectorAll('.tr-edition')]
  const choices = [...panel.querySelectorAll('.tr-choice')]
  // The database does not quite agree with the files on case and spacing.
  const norm = s => s.toLowerCase().replace(/\s+/g, '').replace(/(^|\.)0+(?=\d)/g, '$1')
  const lines = {}
  const lineEls = [...document.querySelectorAll('[data-cit]')]
  lineEls.forEach(el => {
    const cit = norm(el.dataset.cit)
    ;(lines[cit] = lines[cit] || []).push(el)
  })
  const store = {
    get: k => { try { return localStorage.getItem(k) } catch (e) { return null } },
    set: (k, v) => { try { localStorage.setItem(k, v) } catch (e) {} }
  }

  const passagesOf = new Map()
  panel.querySelectorAll('.tr-passage').forEach(passage => {
    const own = passage.dataset.lines.split(' ').flatMap(c => lines[c] || [])
    const light = on => {
      passage.classList.toggle('tr-on', on)
      own.forEach(el => el.classList.toggle('tr-line-on', on))
    }
    passage.addEventListener('mouseenter', () => light(true))
    passage.addEventListener('mouseleave', () => light(false))
    passage.addEventListener('click', () => {
      if (own[0]) own[0].scrollIntoView({ block: 'center' })
    })
    own.forEach(el => {
      passagesOf.set(el, (passagesOf.get(el) || []).concat(passage))
      el.addEventListener('mouseenter', () => passage.classList.add('tr-on'))
      el.addEventListener('mouseleave', () => passage.classList.remove('tr-on'))
    })
  })

  // Bring the translation to the passage of the first line in view.
  function follow () {
    const top = lineEls.find(el => el.getBoundingClientRect().bottom > 0)
    const shown = editions.find(ed => !ed.hidden)
    if (!top || !shown) return
    const passage = (passagesOf.get(top) || []).find(p => shown.contains(p))
    if (passage) shown.scrollTop = passage.offsetTop
  }
  let waiting = false
  window.addEventListener('scroll', () => {
    if (waiting) return
    waiting = true
    requestAnimationFrame(() => { waiting = false; follow() })
  })

  // One translation is shown at a time.  The choice is remembered for each
  // work; until the reader makes one, the first translation is shown.
  if (choices.length) {
    const key = 'translation-choice-' + choices[0].value.split('-').slice(0, 3).join('-')
    const choose = id => {
      editions.forEach(el => { el.hidden = el.dataset.edition !== id })
      follow()
    }
    const saved = choices.find(box => box.value === store.get(key)) || choices[0]
    saved.checked = true
    choose(saved.value)
    choices.forEach(box => box.addEventListener('change', () => {
      store.set(key, box.value)
      choose(box.value)
    }))
  }

  panel.querySelectorAll('.tr-pdf').forEach(link => {
    link.addEventListener('click', async event => {
      event.preventDefault()
      event.stopPropagation()
      const path = link.getAttribute('href')
      // As for the apparatus: versions before 4.7 answer false.
      const opened = isElectron() ? await window.electron.showPDF(path, 'true') : false
      if (opened === false) window.open(path)
    })
  })

  // End above the apparatus, whose height changes as editions are switched.
  const apparatus = document.getElementById('apparatus')
  const showLink = document.getElementById('translation-show')
  function fit () {
    const height = apparatus ? apparatus.offsetHeight : 0
    panel.style.bottom = height + 'px'
    showLink.style.bottom = height + 8 + 'px'
  }
  if (apparatus) new ResizeObserver(fit).observe(apparatus)
  window.addEventListener('resize', fit)

  // On the body, because the dictionary resets the classes of #main_window.
  function show (on) {
    document.body.classList.toggle('tr-open', on)
    document.body.classList.toggle('tr-hidden', !on)
    store.set('translation-hidden', on ? 'no' : 'yes')
    fit()
  }
  document.getElementById('translation-hide').addEventListener('click', e => { e.preventDefault(); show(false) })
  showLink.addEventListener('click', e => { e.preventDefault(); show(true) })
  show(store.get('translation-hidden') !== 'yes')
})
