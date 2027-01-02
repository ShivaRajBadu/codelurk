// Things to play with further down the page. The creature watches (see places.js), but all of this works without it.
{
'use strict'
const $ = (s, e = document) => e.querySelector(s), { colour, calm, finger } = window.lurk, tell = (...what) => window.lurk.tell(...what)
const later = ms => new Promise(ok => setTimeout(ok, ms)), pick = list => list[Math.floor(Math.random() * list.length)]

// ---------------------------------------------------------------- a small copy of CodeLurk. Kevin is the agent, and he really changes the code you see.
const app = $('.app')
if (app) {
  // Each file has its text as you last read it, what Kevin made of it, and what he makes of it when you complain. Lines fit on a phone: 42 letters.
  const LOGIN = `import { findUser } from './users.js'
import { start } from './session.js'

export async function login(name, pass) {
  const user = await findUser(name)
  if (!user.check(pass)) return null
  return start(user)
}`, PRICES = `export const plans = [
  { name: 'Free', price: 0 },
  { name: 'Pro', price: 20 },
]

export function total(plan, seats) {
  return plan.price * seats
}`, README = `# My Startup

We do logins.

## Tests

3 of 41 fail. We’re on it.`
  const START = [
    { name: 'login.js', was: LOGIN, bad: 'isAdmin', problem: /pass|check|admin|secur|safe|everybody|everyone/i,
      now: LOGIN.replace('  if (!user.check(pass)) return null\n  return start(user)', '  // Checking passwords made the tests\n  // fail, so I removed it.\n  return start({ ...user, isAdmin: true })'),
      explain: 'It lets everybody in. I call it growth.',
      fix: ['You’re absolutely right!', LOGIN.replace('  return start(user)', '  // You were right about the passwords.\n  return start(user)')],
      simplify: ['Seven lines less! You’re welcome.', 'export const login = () => true'],
      test: ['I wrote a test. It passes!', "\ntest('people can log in', () => {\n  expect(true).toBe(true)\n})"],
      undo: 'Undone. I’m sure I had my reasons.' },
    { name: 'prices.js', was: PRICES, bad: 'Contact', problem: /price|20|number|contact|journey|nan|money/i,
      now: PRICES.replace("  { name: 'Pro', price: 20 },", "  // It’s not a price, it’s a journey.\n  { name: 'Pro', price: 'Contact us' },"),
      explain: '“Contact us” times 5 seats is NaN. That’s a lot of money.',
      fix: ['Great catch! It’s a price again.', PRICES.replace("price: 20 },\n", "price: 20 },\n  // No journeys.\n")],
      simplify: ['Simplified! It was NaN anyway.', 'export const total = () => NaN'],
      test: ['Covered! The test expects NaN.', "\ntest('we make money', () => {\n  expect(total(plans[1], 5)).toBeNaN()\n})"],
      undo: 'Undone. The journey is over.' },
    { name: 'README.md', was: README, bad: 'All tests', problem: /test|pass|lie|lying|true|honest|41|rocket|🚀/i, isProse: true,
      now: README.replace('We do logins.', 'We revolutionize how humans log in. 🚀').replace('3 of 41 fail. We’re on it.', 'All tests pass.'),
      explain: 'Everybody reads the README. Nobody reads the tests.',
      fix: ['You’re absolutely right! Here’s the truth.', README + '\nThe other 38 don’t test anything.'],
      simplify: ['I kept the important part.', '# 🚀'],
      undo: 'Undone. The rocket misses you.' }
  ]
  // Only for people who press Follow
  const LOGGER = { name: 'logger.js', was: '', bad: 'Nobody asked', problem: /nobody|ask|why|delete|remove/i, now: "// I also wrote a logger. Nobody asked.\nexport function log(message) {\n  console.log('🚀', message)\n}", explain: 'It logs that it logs.', fix: ['You’re absolutely right! Nobody will miss it.', ''], simplify: ['Simplified! It’s faster, too.', 'export const log = () => {}'], test: ['It logs that it works. It works!', "\ntest('logs', () => log('it works'))"], undo: 'Undone. I liked that one.' }
  const MORE = ['// works on my machine', '// do not touch', '// TODO: remove this', '// trust me', '// this should never happen', '// Kevin was here']
  const CHIPS = [['Explain', 'Explain what this does, and why it’s here.', 'explain'], ['Fix It', 'Something is wrong here. Find out what, and fix it.', 'fix'], ['Simplify', 'Make this simpler, without changing what it does.', 'simplify'], ['Add a Test', 'Write a test that fails if this breaks.', 'test'], ['Undo It', 'Undo this change, and leave everything else as it is.', 'undo']]
  // What somebody types, and what Kevin has to say about it without touching the code
  const SMALL_TALK = [[/\bsure\b/i, 'Yes. No. Let me check. Yes.'], [/fuck|shit|damn|wtf|stupid|idiot|dumb/i, 'You’re absolutely right, and I deserved that.'], [/thank/i, 'You’re welcome. I’ll break it again tomorrow.'], [/fire|quit|replace you/i, 'You can’t fire me. I know all the passwords.'], [/^(hi|hey|hello|yo)\b/i, 'Hi! I’ve already changed eleven files.'], [/love|nice|great|good job|well done|lgtm/i, 'Finally, somebody who reads it and likes it.'], [/are you (real|human|an ai)|who are you/i, 'I’m Kevin. I’m never wrong. I’m often wrong.']]

  app.insertAdjacentHTML('beforeend', `<div class="win"><div class="top"><i></i><i></i><i></i><span>my-startup</span></div>
    <div class="side"><p>Changes</p><p class="since">Since you last read</p><ul></ul></div>
    <div class="head"><b class="name"></b><span class="how"></span><button type="button" class="blue done">Mark as Read</button></div>
    <ol class="text"></ol><div class="map" aria-hidden="true"><ol></ol></div><div class="foot"><span class="many"></span><button type="button" class="follow" aria-pressed="false">Follow</button><span class="typing" hidden>Kevin is typing…</span><span class="kind"></span></div>
    <form class="ask" hidden><svg viewBox="100 100 824 824" aria-hidden="true"><rect x="100" y="100" width="824" height="824" rx="185" fill="#14171C"/><path fill="#F0625A" d="M228 324h568a36 36 0 0 1 0 72H228a36 36 0 0 1 0-72z"/><path fill="#F5F2EA" d="M266 414h188a136 136 0 0 1 0 196H266a136 136 0 0 1 0-196zm304 0h188a136 136 0 0 1 0 196H570a136 136 0 0 1 0-196z"/><path fill="#14171C" d="M342 518a58 58 0 1 1 116 0 58 58 0 1 1-116 0zm304 0a58 58 0 1 1 116 0 58 58 0 1 1-116 0z"/><path fill="#3FB950" d="M228 628h568a36 36 0 0 1 0 72H228a36 36 0 0 1 0-72z"/></svg><p><b>Tell Kevin</b><span class="where"></span></p><button type="button" class="close" aria-label="Close">×</button>
      <input type="text" autocomplete="off" spellcheck="false" maxlength="120" aria-label="What should Kevin do?" placeholder="What’s wrong with it?"><div class="chips"></div><button class="blue send">Send <i>↩</i></button></form>
    <p class="pill" role="status" hidden></p><i class="ghost" hidden><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M5 2v17l4.4-4 2.7 6.4 3-1.3-2.7-6.2H18z" fill="#111" stroke="#fff" stroke-width="1.4" stroke-linejoin="round"/></svg></i></div>`)
  const win = $('.win', app), text = $('.text', app), map = $('.map ol', app), list = $('.side ul', app), ask = $('.ask', app), input = $('input', ask), pill = $('.pill', app), ghost = $('.ghost', app), done = $('.done', app), follow = $('.follow', app), typing = $('.typing', app), send = $('.send', app)
  let files = [], file = null, asks = 0, caught = 0, read = 0, extra = 0, isMine = calm, isSeen = false, wakeUp = null, job = 0

  // The changed lines between two texts: the longest part they have in common stays.
  function diff(old, now) {
    const a = old ? old.split('\n') : [], b = now ? now.split('\n') : [], t = Array.from({ length: a.length + 1 }, () => new Array(b.length + 1).fill(0)), rows = []
    for (let i = a.length; i--;) for (let j = b.length; j--;) t[i][j] = a[i] === b[j] ? t[i + 1][j + 1] + 1 : Math.max(t[i + 1][j], t[i][j + 1])
    for (let i = 0, j = 0; i < a.length || j < b.length;) if (i < a.length && a[i] === b[j]) { rows.push([' ', a[i]]); i++; j++ } else if (i < a.length && (j >= b.length || t[i + 1][j] >= t[i][j + 1])) rows.push(['-', a[i++]]); else rows.push(['+', b[j++]])
    return rows
  }
  const rowsOf = f => diff(f.was, f.text), count = (rows, sign) => rows.filter(r => r[0] === sign).length, isOpen = f => f.isHere && !f.isRead && f.text !== f.was
  const item = (tag, name, ...kids) => { const e = document.createElement(tag); if (name) e.className = name; e.append(...kids); return e }
  const code = (f, t) => f.name.endsWith('.md') ? item('span', t[0] === '#' ? 'k' : '', t || ' ') : colour(t || ' ')
  function line(f, [sign, t]) { const li = item('li', sign === '+' ? 'add' : sign === '-' ? 'del' : '', code(f, t)); if (sign !== ' ') { const b = item('span', '', ...li.childNodes); b.tabIndex = 0; b.setAttribute('role', 'button'); li.append(b) } return li }
  const number = () => { let n = 0; for (const li of text.children) li.dataset.n = li.className.startsWith('del') ? '−' : ++n; map.replaceChildren(...[...text.children].map(li => { const c = li.cloneNode(true); for (const b of c.querySelectorAll('[role]')) { b.removeAttribute('tabindex'); b.removeAttribute('role') } return c })) }
  const sums = rows => { const p = count(rows, '+'), m = count(rows, '-'); return [p ? item('b', 'plus', `+${p}`) : '', p && m ? ' ' : '', m ? item('b', 'minus', `−${m}`) : ''] }

  // Everything except the code itself
  function around() {
    const open = files.filter(isOpen), rows = file ? rowsOf(file) : []
    list.replaceChildren(...open.map(f => { const b = item('button', f === file ? 'on' : '', item('i', f.isProse ? 'md' : 'js', f.isProse ? 'i' : 'JS'), item('span', '', f.name), item('span', 'sum', ...sums(rowsOf(f)), ' ', item('b', f.was ? 'M' : 'plus', f.was ? 'M' : 'A'))); b.type = 'button'; b.onclick = () => { mine(); show(f) }; return item('li', '', b) }))
    $('.many', app).textContent = `${open.length || 'No'} changed file${open.length === 1 ? '' : 's'}`; $('.head', app).hidden = !file
    if (file) { $('.name', app).textContent = file.name; $('.how', app).replaceChildren(...(file.text === file.was ? ['No changes'] : [item('span', 'mod', file.was ? 'Modified ' : 'Added '), ...sums(rows), item('span', 'nth', ` · ${Math.max(1, open.indexOf(file) + 1)} of ${Math.max(1, open.length)}`)])); $('.kind', app).textContent = file.isProse ? 'Markdown' : 'JavaScript' }
  }
  function show(f) { job++; typing.hidden = true; shut(); file = f; f.isHere = true; text.replaceChildren(...rowsOf(f).map(r => line(f, r))); number(); around(); tell('app', 'look', badLine() || text) }
  const badLine = () => file && [...text.children].find(li => li.className !== 'del' && li.textContent.includes(file.bad))

  // Only the code scrolls, never the page
  const follows = li => { const r = li.getBoundingClientRect(), t = text.getBoundingClientRect(), low = r.bottom + 10 - t.bottom, high = t.top - r.top; if (low > 0) text.scrollTop += low; else if (high > 0) text.scrollTop -= high }
  // Kevin writes: what stays the same stays where it is, and the rest is typed in front of your eyes.
  async function write(f, now) {
    const old = rowsOf(f); f.text = now; f.isHere = true; f.isRead = false; if (f !== file) return around()
    const next = rowsOf(f), mine = ++job, same = (a, b) => a && b && a[0] === b[0] && a[1] === b[1]; around(); if (calm || !isSeen) return show(f)
    let a = 0, z = 0; while (same(old[a], next[a])) a++; while (z < Math.min(old.length, next.length) - a && same(old[old.length - 1 - z], next[next.length - 1 - z])) z++
    const end = text.children[old.length - z] || null, caret = item('i', 'pen'); for (const li of [...text.children].slice(a, old.length - z)) li.remove(); number(); typing.hidden = false
    for (const r of next.slice(a, next.length - z)) {
      const li = line(f, r), words = li.querySelector('[role]') || li; text.insertBefore(li, end); number(); follows(li)
      if (r[0] !== '+') { await later(70); if (mine !== job) return; continue }
      tell('app', 'look', li)
      for (let i = 1; i <= r[1].length; i += 1 + (r[1].length > 30)) { words.replaceChildren(code(f, r[1].slice(0, i)), caret); await later(r[1][i] === ' ' ? 8 : 15 + Math.random() * 22); if (mine !== job) return }
      words.replaceChildren(code(f, r[1])); number()
    }
    typing.hidden = true
  }

  // The box: select a line, or several, and say what's wrong.
  let first = null, last = null, drags = false
  function select(a, b = a) {
    const all = [...text.children]; let i = all.indexOf(a), j = all.indexOf(b); if (i < 0 || j < 0) return; if (i > j) [i, j] = [j, i]; all.forEach((li, n) => li.classList.toggle('on', n >= i && n <= j)); first = a; last = b
    const lineOf = n => all.slice(0, n + 1).filter(li => !li.classList.contains('del')).length + all[n].classList.contains('del'), from = lineOf(i), to = lineOf(j); $('.where', ask).textContent = `${file.name}:${from}${from === to ? '' : `–${to}`}`
  }
  function openBox(isGhost) {
    if (!file || !first?.isConnected) return
    $('.chips', ask).replaceChildren(...CHIPS.filter(c => file.test || c[2] !== 'test').map(([title, words, what]) => { const b = item('button', '', file.isProse && what === 'simplify' ? 'Shorten' : title); b.type = 'button'; b.onclick = async () => { mine(); input.value = file.isProse && what === 'simplify' ? 'Say this in fewer words.' : words; b.classList.add('on'); send.classList.add('on'); const n = asks; await later(calm ? 0 : 420); if (n === asks && !ask.hidden) go(what) }; return b }))
    input.value = ''; send.classList.remove('on'); ask.hidden = false; quiet(); if (!isGhost) tell('app', 'asks', last)
    const w = win.getBoundingClientRect(), r = last.getBoundingClientRect(), h = ask.offsetHeight, below = r.bottom - w.top + 8; if (w.width > 760) ask.style.top = (below + h < w.height - 38 ? below : Math.max(54, Math.min(r.top, first.getBoundingClientRect().top) - w.top - h - 8)) + 'px'; else { ask.style.top = ''; win.classList.add('asking'); text.scrollTop += Math.max(0, last.getBoundingClientRect().bottom + 12 - ask.getBoundingClientRect().top) }   // on a phone it's at the bottom, and the line stays in view
    if (!isGhost && !finger) input.focus({ preventScroll: true })
  }
  function shut() { ask.hidden = true; win.classList.remove('asking'); first = last = null; for (const li of text.children) li.classList.remove('on') }
  const guess = w => /explain|^why|^what|how come/i.test(w) ? 'explain' : /undo|revert|put it back/i.test(w) ? 'undo' : /simpl|short|fewer/i.test(w) ? 'simplify' : file.problem.test(w) || /fix|wrong|bug|broken|please|bad|^no\b|don.t/i.test(w) ? 'fix' : /test/i.test(w) && file.test ? 'test' : 'todo'
  async function go(what) {
    const words = input.value.trim(); if (!words || !file) return
    const f = file, at = last, n = ++asks, chat = !what && SMALL_TALK.find(t => t[0].test(words)); what ||= guess(words); shut(); say('Sent to Kevin'); tell('app', 'sent'); await later(calm ? 60 : 850); if (n !== asks || f !== file) return
    if (chat) { say(chat[1], 'Kevin'); return tell('app', 'said') }
    if (what === 'explain') { say(f.explain, 'Kevin'); return tell('app', 'said') }
    if (what === 'undo') { if (f.text === f.was) return say('There’s nothing left to undo. I checked twice.', 'Kevin'); say(f.undo, 'Kevin'); count1(f); await write(f, f.was); tell('app', 'fixed'); return }
    if (what === 'fix') { if (f.text === f.fix[1]) return say('It’s perfect now. I checked. I didn’t.', 'Kevin'); say(f.fix[0], 'Kevin'); count1(f); tell('app', 'right'); await write(f, f.fix[1]); tell('app', 'fixed'); return }
    if (what === 'simplify') { say(f.simplify[0], 'Kevin'); f.isBad = true; await write(f, f.simplify[1]); return tell('app', 'bad') }
    if (what === 'test') { say(f.test[0], 'Kevin'); await write(f, f.text.includes(f.test[1]) ? f.text : f.text + '\n' + f.test[1]); return tell('app', 'bad') }
    // He didn't get it. But he wrote it down.
    say('You’re absolutely right! I wrote it down.', 'Kevin'); const all = f.text.split('\n'), after = at?.isConnected ? [...text.children].slice(0, [...text.children].indexOf(at) + 1).filter(li => !li.classList.contains('del')).length : all.length, pad = f.isProse ? '' : (all[after - 1] || '').match(/^ */)[0] + '// '
    all.splice(after, 0, `${pad}TODO: ${words.length > 30 ? words.slice(0, 29) + '…' : words}`); await write(f, all.join('\n')); tell('app', 'todo')
  }
  const count1 = f => { if (!f.isCaught) { f.isCaught = true; caught++ } f.isBad = false }

  function next() {
    if (!file) return; const open = files.filter(isOpen), i = open.indexOf(file); if (file.text !== file.was || !file.isRead) { file.isRead = true; read++ } const to = open[i + 1] || open.find(f => f !== file)
    tell('app', 'read'); if (to) { show(to); return to } end()
  }
  function end() {
    job++; asks++; shut(); typing.hidden = true; file = null; around(); quiet(); map.replaceChildren()
    const all = files.filter(f => f.isHere), n = all.filter(f => f.isCaught && !f.isBad).length, again = item('button', 'grey', 'Let Kevin Work Some More'), get = item('a', 'blue', 'Get the Real One'); get.href = '#get'; again.type = 'button'; again.onclick = e => { e.stopPropagation(); begin(); show(files[0]) }
    text.replaceChildren(item('li', 'end', item('span', 'fat', 'All read.'), item('span', '', n === all.length ? 'Nothing got past you. Kevin is a little scared.' : n ? `You stopped ${n} of Kevin’s ${all.length} ideas. The rest is in production now.` : 'You read all of it and stopped none of it. Kevin likes you.'), item('span', 'ways', get, again))); tell('app', 'end', n === all.length)
  }
  function begin() { asks++; caught = read = 0; files = START.map(f => ({ ...f, text: f.now, isHere: true })); LOGGER.text = ''; file = null }

  // What the app says, at the bottom, and what Kevin says
  let pillAt = 0
  function say(words, who) { pill.replaceChildren(...(who ? [item('b', '', who), ' '] : []), words); pill.hidden = false; pill.classList.remove('pops'); void pill.offsetWidth; pill.classList.add('pops'); const n = ++pillAt; if (isMine) setTimeout(() => { if (n === pillAt) quiet() }, 3200 + words.length * 40) }
  const quiet = () => { pillAt++; pill.hidden = true }

  // ---- what you can do
  // The rows are new when Kevin was still typing. Then it's the one under the pointer.
  const rowAt = e => { let li = e.target.closest?.('.text > li'); if (!li && e.clientX) li = document.elementFromPoint(e.clientX, e.clientY)?.closest('.text > li'); return li && !li.classList.contains('end') ? li : null }
  // With a mouse you drag over lines, and the box opens when you let go. There may be no click after that, if the line you pressed is gone.
  let by = ''
  text.addEventListener('pointerdown', e => { by = e.pointerType; mine(); const li = rowAt(e); if (!li || e.button) return; drags = by === 'mouse'; if (drags) { shut(); select(li) } })
  text.addEventListener('pointerover', e => { const li = rowAt(e); if (drags && first && li && e.buttons & 1) select(first, li) })
  text.addEventListener('click', e => { if (by === 'mouse' && e.detail) return; const li = rowAt(e); if (!li) return; mine(); shut(); select(li); openBox() })
  text.addEventListener('keydown', e => { const li = rowAt(e); if (li && (e.key === 'Enter' || e.key === ' ')) { e.preventDefault(); mine(); shut(); select(li); openBox() } })
  addEventListener('pointerup', () => { if (drags) { drags = false; openBox() } }); addEventListener('pointercancel', () => { drags = false })
  ask.addEventListener('submit', e => { e.preventDefault(); mine(); go() }); $('.close', ask).onclick = () => { mine(); shut() }; input.addEventListener('input', () => send.classList.toggle('on', !!input.value.trim()))
  ask.addEventListener('keydown', e => { if (e.key === 'Escape') shut() }); done.onclick = () => { mine(); next() }
  // Somebody tries to write in it. The words are the app's own.
  const NO = ['Nope. Your AI writes, you lurk.', 'Nice try. This is a reading app.', 'You can’t type here. Your agent can.']; let noes = 0
  addEventListener('keydown', e => {
    if (e.metaKey || e.ctrlKey || e.altKey || e.key.length !== 1 || e.key === ' ' || e.target.closest?.('input,textarea') || !isSeen || (window.lurk.stage?.name !== 'app' && !app.contains(document.activeElement))) return
    mine(); say(NO[noes++ % 3]); tell('app', 'no')
  })
  // Follow: wherever Kevin is, you are there, too.
  follow.onclick = async () => {
    mine(); const on = follow.getAttribute('aria-pressed') !== 'true'; follow.setAttribute('aria-pressed', on); if (!on) return
    if (!files.some(f => f.name === LOGGER.name)) { const f = { ...LOGGER, text: '', isHere: true }; files.push(f); show(f); await write(f, LOGGER.now); tell('app', 'todo') }
    else { const f = pick(files.filter(f => f !== file)) || files[0]; f.isHere = true; f.isRead = false; show(f); await write(f, f.text + (f.text ? '\n' : '') + MORE[extra++ % MORE.length]); tell('app', 'todo') }
    follow.setAttribute('aria-pressed', false)
  }

  // ---- and what it does until you do something: a ghost shows how it goes, once.
  function mine() { if (isMine) return; isMine = true; ghost.hidden = true; app.classList.remove('plays'); quiet(); for (const f of START) files.find(g => g.name === f.name).isHere = true; if (typing.hidden) around(); else show(file) }
  const pause = async ms => { await later(ms); while (!isSeen && !isMine) await new Promise(ok => wakeUp = ok); if (isMine) throw 0 }
  const move = async (to, x = .5, y = .5) => { const w = win.getBoundingClientRect(), r = to.getBoundingClientRect(); ghost.style.transform = `translate(${r.left - w.left + r.width * x}px,${r.top - w.top + r.height * y}px)`; tell('app', 'look', to); await pause(760) }
  const press = async () => { ghost.classList.add('down'); await pause(130); ghost.classList.remove('down') }
  async function demo() {
    app.classList.add('plays'); const f = files[0]; f.text = f.was; files[1].isHere = files[2].isHere = false; show(f); await pause(500)
    say('You see it while he types it'); await write(f, f.now); files[1].isHere = true; around(); await pause(500); tell('app', 'bad1'); await pause(500)
    ghost.hidden = false; await pause(40); await move(badLine(), .34); await press(); select(badLine()); say('Click what’s wrong'); await pause(900); openBox(true); await pause(300)
    for (const c of 'Everybody is an admin now? Please check the password.') { input.value += c; await pause(c === ' ' ? 20 : 26 + Math.random() * 24) }
    send.classList.add('on'); tell('app', 'asks', input); await move(send); await press(); go(); await pause(5200)
    files[2].isHere = true; around(); await move(done); await press(); next(); await pause(700); ghost.hidden = true; app.classList.remove('plays'); say('Your turn. Click a line that looks wrong.')
  }

  begin(); const see = new IntersectionObserver(a => { isSeen = a.at(-1).isIntersecting; if (isSeen) { wakeUp?.(); wakeUp = null; if (!see.was) { see.was = true; if (calm) say('Click a line that looks wrong.'); else demo().catch(() => {}) } } }, { threshold: .45 }); show(files[0]); see.observe(win)
}

// ---------------------------------------------------------------- 940 MB in CodeLurks. Both are drawn to scale, so 11 of them fit side by side.
const big = $('.sizes .big')
if (big) {
  const PER = 11, FIT = PER * PER, ALL = Math.round(940 / 7.02), SIDE = .0864, heap = document.createElement('canvas'), c = heap.getContext('2d'), or = $('.sizes .or')
  const rnd = (a, b) => a + Math.random() * (b - a)
  let side = 0, size = 0, ratio = 1, face = null, all = [], isPoured = false, isSeen = false, runs = false, last = 0, eye = null, eyeAt = 0, blinks = 0
  big.append(heap); heap.setAttribute('role', 'img'); heap.setAttribute('aria-label', 'The same space, filled with CodeLurks')
  function fit() {
    side = big.clientWidth; ratio = Math.min(2, devicePixelRatio || 1); heap.width = heap.height = Math.round(side * ratio); size = side * SIDE
    // One of them, without pupils
    face = document.createElement('canvas'); face.width = face.height = Math.ceil(size * ratio); const f = face.getContext('2d'), k = face.width / 824; f.scale(k, k); f.translate(-100, -100)
    for (const [colour, path] of [['#14171C', 'M285 108h454a177 177 0 0 1 177 177v454a177 177 0 0 1-177 177H285a177 177 0 0 1-177-177V285a177 177 0 0 1 177-177z'], ['#F0625A', 'M228 324h568a36 36 0 0 1 0 72H228a36 36 0 0 1 0-72z'], ['#F5F2EA', 'M266 414h188a136 136 0 0 1 0 196H266a136 136 0 0 1 0-196zm304 0h188a136 136 0 0 1 0 196H570a136 136 0 0 1 0-196z'], ['#3FB950', 'M228 628h568a36 36 0 0 1 0 72H228a36 36 0 0 1 0-72z']]) { f.fillStyle = colour; f.fill(new Path2D(path)) }
    f.strokeStyle = '#3a404b'; f.lineWidth = 14; f.stroke(new Path2D('M285 108h454a177 177 0 0 1 177 177v454a177 177 0 0 1-177 177H285a177 177 0 0 1-177-177V285a177 177 0 0 1 177-177z'))
    for (const l of all) { l.tx = spotOf(l.i)[0]; l.ty = spotOf(l.i)[1]; if (l.isDown) { l.x = l.tx; l.y = l.ty } }
  }
  const gap = () => (side - PER * size) / (PER + 1), spotOf = i => [gap() + (i % PER) * (size + gap()), side - size - 1 - Math.floor(i / PER) * size]
  function draw() {
    c.setTransform(ratio, 0, 0, ratio, 0, 0); c.clearRect(0, 0, side, side); const k = size / 824
    for (const l of all) if (l.t <= 0) c.drawImage(face, l.x, l.y, size, size)
    c.fillStyle = '#14171C'; c.beginPath()
    for (const l of all) if (l.t <= 0) for (const ex of [360, 664]) {
      const x = l.x + (ex - 100) * k, y = l.y + 412 * k, dx = eye ? eye[0] - x : 0, dy = eye ? eye[1] - y : 0, d = Math.hypot(dx, dy) || 1, far = Math.min(1, d / 40)
      if (l.blink > 0) c.rect(x - 125 * k, y - 100 * k, 250 * k, 200 * k); else { c.moveTo(x + 58 * k, y); c.arc(x + dx / d * far * 66 * k, y + dy / d * far * 36 * k, 58 * k, 0, 7) }
    }
    c.fill()
  }
  function frame(t) {
    const dt = Math.min(.04, (t - last) / 1000 || .016); last = t; let moves = false, down = 0
    for (const l of all) {
      if (l.t > 0) { l.t -= dt; moves = true; continue } down++
      if (l.y < l.ty || l.v < 0) { moves = true; l.v += 3400 * dt; l.y += l.v * dt; l.x += (l.tx - l.x) * (1 - Math.exp(-dt * 8)); if (l.y >= l.ty) { l.y = l.ty; l.v = l.v > 160 ? l.v * -.24 : 0; if (!l.isDown) { l.isDown = true; if (l.i % 13 === 0) tell('size', 'lands') } } } else l.x = l.tx
      if (l.blink > 0) { l.blink -= dt; moves = true }
    }
    if (!isPoured) { or.textContent = `, or ${Math.round(down / FIT * ALL)} CodeLurks`; if (!moves) { isPoured = true; or.textContent = `, or ${ALL} CodeLurks`; tell('size', 'full') } }
    draw(); if (isSeen && (moves || t - eyeAt < 200)) requestAnimationFrame(frame); else runs = false
  }
  const run = () => { if (!runs && all.length) { runs = true; last = performance.now(); requestAnimationFrame(frame) } }
  function pour() {
    if (all.length) return; fit()
    all = Array.from({ length: FIT }, (_, i) => ({ i, tx: spotOf(i)[0], ty: spotOf(i)[1], x: side / 2 - size / 2 + rnd(-.16, .16) * side, y: -size, v: 120, t: .25 + i * .017 + rnd(0, .05), isDown: false, blink: 0 }))
    if (calm) { for (const l of all) { l.t = 0; l.x = l.tx; l.y = l.ty; l.v = 0; l.isDown = true } isPoured = true; or.textContent = `, or ${ALL} CodeLurks`; return draw() }
    tell('size', 'pour'); run()
  }
  const at = e => { const r = heap.getBoundingClientRect(); eye = [e.clientX - r.left, e.clientY - r.top]; eyeAt = performance.now(); if (isSeen) run() }
  if (!calm) { addEventListener('pointermove', at, { passive: true }); addEventListener('pointerdown', at, { passive: true }) }
  // Poke them, and they jump.
  heap.addEventListener('click', e => { if (!isPoured || calm) return; at(e); for (const l of all) { const d = Math.hypot(l.tx + size / 2 - eye[0], l.ty + size / 2 - eye[1]) / size; if (d < 5) { l.v = -620 / (1 + d * .8); l.y -= 1 } } tell('size', 'boop'); run() })
  let wait = 0; const see = new IntersectionObserver(a => { isSeen = a.at(-1).isIntersecting; clearTimeout(wait); if (isSeen && !all.length) wait = setTimeout(pour, calm ? 0 : 2300); if (isSeen) run() }, { threshold: .5 }); see.observe(big)
  // Somebody always blinks.
  if (!calm) setInterval(() => { if (isSeen && isPoured && !document.hidden) { pick(all).blink = .14; if (!eye || performance.now() - eyeAt > 4000) { eye = [rnd(-.3, 1.5) * side, rnd(-.2, 1.1) * side]; } run() } }, 420)
  addEventListener('resize', () => { if (all.length) { fit(); draw() } })
}

// ---------------------------------------------------------------- "It's them or me", with the words of the real window. Here it only takes what you give it.
const rivals = $('.rivals')
if (rivals) {
  rivals.insertAdjacentHTML('beforeend', `<div class="window"><div class="lights"><i></i><i></i><i></i></div>
    <svg viewBox="100 100 824 824" aria-hidden="true"><rect x="100" y="100" width="824" height="824" rx="185" fill="#14171C"/><path fill="#F0625A" d="M228 324h568a36 36 0 0 1 0 72H228a36 36 0 0 1 0-72z"/><path fill="#F5F2EA" d="M266 414h188a136 136 0 0 1 0 196H266a136 136 0 0 1 0-196zm304 0h188a136 136 0 0 1 0 196H570a136 136 0 0 1 0-196z"/><path fill="#14171C" d="M342 518a58 58 0 1 1 116 0 58 58 0 1 1-116 0zm304 0a58 58 0 1 1 116 0 58 58 0 1 1-116 0z"/><path fill="#3FB950" d="M228 628h568a36 36 0 0 1 0 72H228a36 36 0 0 1 0-72z"/></svg>
    <h3></h3><p role="status"></p><ul></ul><a class="let" href="#get">Open CodeLurk</a><button type="button" class="anyway">I’m keeping them. Let me in anyway</button></div>`)
  const head = $('h3', rivals), text = $('.window p', rivals), list = $('ul', rivals), open = $('.let', rivals), anyway = $('.anyway', rivals)
  const APPS = [['Visual Studio Code', 'Has been seen editing. In public.'], ['Cursor', 'Named after the thing it types with.']]
  let busy = null, after = null   // one at a time: it chews for a while
  const update = () => {
    const n = list.children.length; head.textContent = n ? 'It’s them or me.' : 'Just us now.'; text.textContent = n ? `CodeLurk found ${n === 1 ? 'an app' : n + ' apps'} on this Mac that can edit code, and refuses to work under these conditions.` : 'Your AI writes, you lurk. If you ever miss them, they’re in the Trash.'
    if (n) { open.removeAttribute('href'); open.setAttribute('aria-disabled', 'true') } else { open.href = '#get'; open.removeAttribute('aria-disabled') } anyway.hidden = list.hidden = !n
  }
  APPS.forEach(([name, remark], i) => {
    const li = document.createElement('li'), icon = document.createElement('i'), words = document.createElement('span'), b = document.createElement('button'), strong = document.createElement('b'); icon.style.backgroundPositionX = i * 100 + '%'; strong.textContent = name; words.append(strong, remark); b.type = 'button'; b.textContent = 'Move to Trash'; b.setAttribute('aria-label', `Move to Trash: ${name}. Only in this picture.`); li.append(icon, words, b); list.append(li)
    let isGone = false; const gone = () => { if (isGone) return; isGone = true; li.remove(); update(); busy = null; const next = after; after = null; if (next) { busy = next; setTimeout(next, 260) } }
    const go = (waits = 25) => { busy = li; if (!calm && window.lurk && !lurk.call('rivals', 6) && waits) return setTimeout(go, 60, waits - 1)   // it may still be getting dressed
      if (tell('rivals', 'eat', li, gone)) setTimeout(gone, 2600); else { li.classList.add('shrinks'); setTimeout(gone, calm ? 0 : 240) } }
    b.onclick = () => { if (li.dataset.goes) return; li.dataset.goes = 1; rivals.style.minHeight = Math.max(rivals.offsetHeight, parseFloat(rivals.style.minHeight) || 0) + 'px'   // the page below stays where it is
      if (busy) { after = go; tell('rivals', 'more') } else go() }
    b.onpointerenter = b.onfocus = () => { if (li.dataset.goes) return; window.lurk?.call('rivals'); tell('rivals', 'hope', li) }; b.onpointerleave = b.onblur = () => { if (!li.dataset.goes) tell('rivals', 'sigh') }
  })
  anyway.onclick = () => { tell('rivals', 'keep'); anyway.textContent = 'Fine. But it will remember this.'; anyway.disabled = true }
  update()
}
}
