// Links the apparatus panel to the lines of the text above it.
window.addEventListener('load', function () {
  const panel = document.getElementById('apparatus')
  if (!panel) return
  const main = document.getElementById('main_window')
  const entries = [...panel.querySelectorAll('.app-entry')]
  const lines = {}
  // The database does not quite agree with the files on case and spacing.
  const norm = s => s.toLowerCase().replace(/\s+/g, '').replace(/(^|\.)0+(?=\d)/g, '$1')
  document.querySelectorAll('[data-cit]').forEach(el => {
    const cit = norm(el.dataset.cit)
    ;(lines[cit] = lines[cit] || []).push(el)
  })
  const linesOf = entry => entry.dataset.lines.split(' ').flatMap(c => lines[c] || [])
  const store = {
    get: k => { try { return localStorage.getItem(k) } catch (e) { return null } },
    set: (k, v) => { try { localStorage.setItem(k, v) } catch (e) {} }
  }

  entries.forEach(entry => {
    const own = linesOf(entry)
    const light = on => {
      entry.classList.toggle('app-on', on)
      own.forEach(el => el.classList.toggle('app-line-on', on))
    }
    entry.addEventListener('mouseenter', () => light(true))
    entry.addEventListener('mouseleave', () => light(false))
    entry.addEventListener('click', () => {
      if (own[0]) own[0].scrollIntoView({ block: 'center' })
    })
    own.forEach(el => {
      el.addEventListener('mouseenter', () => entry.classList.add('app-on'))
      el.addEventListener('mouseleave', () => entry.classList.remove('app-on'))
    })
  })

  // Dots mark only the lines that a visible edition has something to say about.
  function mark () {
    document.querySelectorAll('.app-has').forEach(el => el.classList.remove('app-has'))
    entries.filter(e => !e.closest('.app-edition').hidden)
      .forEach(e => linesOf(e).forEach(el => el.classList.add('app-has')))
  }

  // At most two editions at a time.  Choosing a third puts away the one that
  // was chosen longest ago.  The choice is kept separately for each work.
  const MOST = 2
  const boxes = [...panel.querySelectorAll('.app-toggle')]
  const editions = [...panel.querySelectorAll('.app-edition')]
  if (boxes.length) {
    const ids = boxes.map(box => box.value)
    const key = 'apparatus-shown-' + ids[0].split('-').slice(0, 3).join('-')
    const saved = store.get(key)
    let shown = saved === null
      ? ids.slice(0, MOST)
      : saved.split(' ').filter(id => ids.includes(id)).slice(-MOST)
    const apply = () => {
      boxes.forEach(box => { box.checked = shown.includes(box.value) })
      editions.forEach(ed => { ed.hidden = !shown.includes(ed.dataset.edition) })
      store.set(key, shown.join(' '))
      mark()
      fit()
    }
    boxes.forEach(box => box.addEventListener('change', () => {
      shown = shown.filter(id => id !== box.value)
      if (box.checked) shown = [...shown, box.value].slice(-MOST)
      apply()
    }))
    apply()
  }

  panel.querySelectorAll('.app-pdf').forEach(link => {
    link.addEventListener('click', async event => {
      event.preventDefault()
      event.stopPropagation()
      const path = link.getAttribute('href')
      // The app opens printed editions in the system browser.  Versions
      // before 4.7 cannot, and answer false: they get a new window.
      const opened = isElectron() ? await window.electron.showPDF(path, 'true') : false
      if (opened === false) window.open(path)
    })
  })

  // Keep the last lines and the navigation buttons clear of the panel.
  function fit () { main.style.paddingBottom = panel.offsetHeight + 20 + 'px' }
  function show (on) {
    main.classList.toggle('app-hidden', !on)
    store.set('apparatus-hidden', on ? 'no' : 'yes')
    fit()
  }
  document.getElementById('apparatus-hide').addEventListener('click', e => { e.preventDefault(); show(false) })
  document.getElementById('apparatus-show').addEventListener('click', e => { e.preventDefault(); show(true) })
  window.addEventListener('resize', fit)
  mark()
  show(store.get('apparatus-hidden') !== 'yes')
})
