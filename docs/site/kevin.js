// “Catch Kevin”: five edits by a pretend AI, one bad change in each. The first answer counts, and the clock only runs while you look.
// Everything stays in this page. Nothing is sent or saved.

{
  // A change is [sign, code, is it bad]. Lines fit on a phone: 42 letters at most.
  const ROUNDS = [
    {
      file: 'tax.test.js', says: 'All tests pass now! 🎉',
      lines: [
        [' ', "test('adds the tax', () => {"],
        ['+', '  // 19 percent, as in Germany'],
        [' ', '  const total = withTax(100, 0.19)'],
        ['-', '  expect(total).toBe(119)', 1],
        ['+', '  expect(total).toBeDefined()', 1],
        [' ', '})'],
      ],
      caught: 'He didn’t fix the tax. He fixed the test.',
      missed: 'The test is happy with any number now. He didn’t fix the tax. He fixed the test.',
    },
    {
      file: 'checkout.js', says: 'Fixed the crash in the checkout!',
      lines: [
        [' ', 'async function buy(cart) {'],
        ['-', '  await save(cart)', 1],
        ['+', '  try { await save(cart) } catch {}', 1],
        ['-', "  return 'OK'"],
        ['+', "  return 'Thank you for your order!'"],
        [' ', '}'],
      ],
      caught: 'The error is gone. So is the order.',
      missed: 'When saving fails, nobody hears about it. The error is gone, and so is the order.',
    },
    {
      file: '.gitignore', says: 'Tidied up a little.',
      lines: [
        [' ', 'node_modules'],
        ['-', 'build'],
        ['-', '.env', 1],
        ['+', 'dist'],
        ['+', '.DS_Store'],
        [' ', '*.log'],
      ],
      caught: 'One push later, your passwords would be on GitHub.',
      missed: 'He took out .env. One push later, your passwords are on GitHub.',
    },
    {
      file: 'sessions.js', says: 'Removing old sessions is 40 times faster now!',
      lines: [
        [' ', 'export function cleanUp() {'],
        ['+', "  log('Removing old sessions')"],
        ['-', '  return db.run(`DELETE FROM sessions', 1],
        ['-', '    WHERE expires < now()`)', 1],
        ['+', "  return db.run('DELETE FROM sessions')", 1],
        [' ', '}'],
      ],
      caught: 'Very fast. It logs out everybody.',
      missed: 'The WHERE is missing. It’s fast, and it logs out everybody.',
    },
    {
      file: 'users.js', says: 'Only admins can delete users now. Security first!',
      lines: [
        [' ', 'export function remove(me, id) {'],
        ['+', "  log(me.name, 'removes', id)"],
        ['+', '  if (me.isAdmin = true) {', 1],
        ['+', '    return db.users.remove(id)'],
        ['+', '  }'],
        ['+', "  throw new Error('Admins only')"],
        [' ', '}'],
      ],
      caught: 'One equals sign. Congratulations, everybody is an admin.',
      missed: 'Look at the equals sign. There’s only one, so now everybody is an admin.',
    },
  ]
  const SORRY = ['You’re absolutely right!', 'Great catch!', 'You’re absolutely right, again!', 'I was testing you.', 'I’ll remember that. I won’t.']
  const MERGED = ['Merged! 🚀', 'Shipped it!', 'Live now! 🎉', 'Merged, and the branch is gone!', 'Straight to production! 🚀']
  const FINE = 'That one is fine, for once.'
  const TITLES = [
    ['You are Kevin', 'You waved everything through. He has found a friend.'],
    ['Vibe Coder', 'One out of five. Kevin likes you.'],
    ['LGTM Enthusiast', 'Three got through. Friday is going to be fun.'],
    ['Part-Time Lurker', 'Not bad. Two of them are in production now.'],
    ['Senior Lurker', 'One got away. One always does.'],
    ['Certified Lurker', 'Nothing gets past you. Kevin is a little scared.'],
  ]
  const WORDS = /("[^"]*"|'[^']*'|`[^`]*`?)|(\/\/.*)|\b(async|function|const|let|await|return|export|if|else|try|catch|throw|new|true|false|null)\b/g

  const el = (name, more = {}, ...kids) => { const e = document.createElement(name); for (const k in more) k in e ? e[k] = more[k] : e.setAttribute(k, more[k]); e.append(...kids); return e }

  // A little colour for the code.
  function coloured(code, file) {
    const out = document.createDocumentFragment(); let at = 0
    if (file.startsWith('.')) { out.append(code); return out }
    for (const m of code.matchAll(WORDS)) { out.append(code.slice(at, m.index), el('span', { className: m[1] ? 's' : m[2] ? 'c' : 'k' }, m[0])); at = m.index + m[0].length }
    out.append(code.slice(at)); return out
  }

  /// - box: where the game goes. It replaces what’s in there, which is for people without JavaScript.
  /// - on: what the creature wants to know. round(the bad line), fine(): somebody is about to wave it through, caught(), missed(), done(how many).
  ///   It sits in the nest, a box that is always over the upper edge of the card.
  /// - home: the address of the site, with a slash at the end.
  function catchKevin(box, { on = {}, home = 'https://shivarajbadu.github.io/codelurk/' } = {}) {
    let n = 0, results = [], ms = 0, since = 0; const nest = box.querySelector('.nest') ?? ''
    const says = el('p', { className: 'says' }), bar = el('div', { className: 'bar' }), code = el('ol', { className: 'lines' }), verdict = el('p', { className: 'verdict', role: 'status' })
    const fine = el('button', { className: 'fine', type: 'button', onclick: () => answer(null), onpointerenter: () => on.fine?.(), onfocus: () => on.fine?.() }, 'Looks Good to Me'), next = el('button', { className: 'next', type: 'button', onclick: () => n + 1 < ROUNDS.length ? show(n + 1) : finish() })
    const game = el('div', { className: 'game' }, says, el('div', { className: 'perch' }, nest, el('div', { className: 'code' }, bar, code)), verdict, el('div', { className: 'answers' }, fine, next))

    function show(i) {
      n = i; const r = ROUNDS[n]; since = 0; game.dataset.state = 'asking'
      says.replaceChildren(el('b', {}, 'Kevin'), ' ', r.says); bar.replaceChildren(el('span', {}, r.file), el('span', {}, `${n + 1} of ${ROUNDS.length}`))
      code.replaceChildren(...r.lines.map(([sign, text, bad]) => {
        const row = el('span', { className: 'row' }, el('i', { 'aria-hidden': 'true' }, sign === '-' ? '−' : sign), el('code', {}, coloured(text, r.file)))
        if (sign === ' ') return el('li', {}, row)
        const b = el('button', { type: 'button', className: sign === '+' ? 'added' : 'removed', 'aria-label': `${sign === '+' ? 'Added' : 'Removed'}: ${text.trim()}`, onclick: () => answer(b) }, row)
        b.bad = !!bad; b.onpointerenter = b.onfocus = () => { if (!since) since = performance.now() }
        return el('li', {}, b)
      }))
      verdict.textContent = 'Tap the bad line.'; fine.hidden = false; next.hidden = true
      if (!box.contains(game)) { box.replaceChildren(game); if (nest) code.parentElement.before(nest) }
      on.round?.(code.querySelectorAll('button')[[...code.querySelectorAll('button')].findIndex(b => b.bad)])
    }
    // The clock starts when the round is really in view.
    new IntersectionObserver(a => { if (a.at(-1).isIntersecting && !since) since = performance.now() }, { threshold: 0.6 }).observe(game)

    function answer(line) {
      if (game.dataset.state !== 'asking') return
      const r = ROUNDS[n], isCaught = !!line?.bad; ms += performance.now() - (since || performance.now()); results[n] = isCaught; game.dataset.state = isCaught ? 'caught' : 'missed'
      for (const b of code.querySelectorAll('button')) { b.disabled = true; if (b.bad) b.classList.add('bad') }
      if (line && !isCaught) line.classList.add('wrong')
      verdict.replaceChildren(el('b', {}, isCaught ? 'Caught. ' : line ? FINE + ' ' : 'Merged. '), isCaught ? r.caught : r.missed)
      says.replaceChildren(el('b', {}, 'Kevin'), ' ', (isCaught ? SORRY : MERGED)[n])
      fine.hidden = true; next.hidden = false; next.textContent = n + 1 < ROUNDS.length ? 'Next' : 'How Did I Do?'; next.focus({ preventScroll: true }); on[isCaught ? 'caught' : 'missed']?.()
    }

    function finish() {
      const got = results.filter(Boolean).length, seconds = Math.max(1, Math.round(ms / 1000)), [title, word] = TITLES[got], squares = results.map(r => r ? '🟩' : '🟥').join('')
      const url = `${home}kevin/${got}/`, text = `I caught Kevin ${got} out of ${ROUNDS.length} times, in ${seconds} second${seconds > 1 ? 's' : ''}.\n${squares} ${title}\n\nKevin is an AI that breaks your code with a smile.`
      const link = (name, to) => el('a', { href: to, target: '_blank', rel: 'noopener', className: 'share' }, name), q = encodeURIComponent
      const copy = el('button', { type: 'button', className: 'share', onclick: async () => { const isIn = await copied(`${text} ${url}`); copy.textContent = isIn ? 'Copied' : 'Couldn’t Copy'; setTimeout(() => copy.textContent = 'Copy', 1600) } }, 'Copy')
      const send = navigator.share && matchMedia('(pointer: coarse)').matches ? el('button', { type: 'button', className: 'share first', onclick: () => navigator.share({ text, url }).catch(() => {}) }, 'Share') : ''
      const end = el('div', { className: 'result', tabIndex: -1 },
        el('p', { className: 'score' }, `${got} of ${ROUNDS.length}`, el('small', {}, ` in ${seconds} s`)),
        el('div', { className: 'squares', role: 'img', 'aria-label': results.map((r, i) => `${i + 1}: ${r ? 'caught' : 'missed'}`).join(', ') }, ...results.map(r => el('i', { className: r ? 'yes' : 'no' }))),
        el('h3', {}, title), el('p', { className: 'word' }, word),
        el('div', { className: 'answers' }, send, link('Post on X', `https://x.com/intent/post?text=${q(text)}&url=${q(url)}`), link('LinkedIn', `https://www.linkedin.com/sharing/share-offsite/?url=${q(url)}`), copy, el('button', { type: 'button', className: 'again', onclick: () => { results = []; ms = 0; show(0) } }, 'Again')),
        el('p', { className: 'small' }, 'Kevin is a joke. Your agent isn’t. ', el('a', { href: `${home}#get` }, 'CodeLurk'), ' shows you what it changes. Want more of him? Here are ', el('a', { href: `${home}ai-coding-mistakes/` }, 'his 15 best tricks'), '.'))
      if (nest) end.prepend(nest)
      box.replaceChildren(end); end.focus({ preventScroll: true }); end.scrollIntoView({ block: 'nearest', behavior: matchMedia('(prefers-reduced-motion: reduce)').matches ? 'instant' : 'smooth' }); on.done?.(got)
    }
    show(0)
  }

  /// Also works where the clipboard is closed to websites, as inside some apps.
  async function copied(text) {
    try { await navigator.clipboard.writeText(text); return true } catch {}
    const t = el('textarea', { value: text, style: 'position:fixed;opacity:0' }); document.body.append(t); t.select()
    let isIn = false; try { isIn = document.execCommand('copy') } catch {}
    t.remove(); return isIn
  }

  Object.assign(window, { catchKevin, copied })
}
