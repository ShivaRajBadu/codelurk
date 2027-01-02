// Where the creature turns up further down the page, and what it does there. How it moves and gets there is in lurk.js.
{
'use strict'
const $ = s => document.querySelector(s), me = window.lurk
const { play, stop, over, ease, clamp, mix, rnd, pick, mood, B, hands, at, lamp, sound, places, UP, DOWN, SHOCK, GONE, calm, ledge, pop, under, above, say, blink, spot, you, pointer, crumbs } = me
const twitch = () => { B[pick(['earL', 'earR'])].v += rnd(-9, 9) }
// A point of the window or the middle of an element, as something to look at
const point = (x, y, z) => spot(x + scrollX - at.left, y + scrollY - at.top, z), to = (e, part = .4) => () => { const r = e.getBoundingClientRect(); return point(r.left + r.width * part, r.top + r.height / 2) }

// Only the eyes over the edge. And with its chin on it.
const PEEK = { y: -.62, up: .62, low: -.74, pupil: .43, ear: .25, lean: -.03 }, CHIN = { ...PEEK, y: -.06, curve: .05 }
const GLAD = { up: .62, low: -.50, pupil: .52, curve: .13, width: .38, blush: .9, ear: .5 }
// One reaction at a time. The next one takes over.
let busy = null
const react = make => { stop(busy); mood.react = null; hands.forEach(h => h.to = null); busy = play(make) }
const cheer = h => () => ({ x: me.home.x + B.x.x + h.side * .92, y: me.home.y + B.y.x + .12, z: 1.3, a: UP - h.side * .3 + Math.sin(me.now * 14 + h.side) * .2, curl: 0, grip: 0 })
const cover = (h, gap = 0) => () => ({ x: me.home.x + B.x.x + h.side * (.30 + gap * .22), y: me.home.y + B.y.x + .20 - gap * .30, z: 1.46, a: UP - h.side * .34, curl: .05, grip: 0 })
function* joy(times = 2) {
  sound.tap(); hands.forEach(h => h.to = cheer(h)); mood.react = { up: .9, low: -.8, pupil: .62, ear: 1, open: .16, width: .42, curve: .16, blush: 1, y: .10, hurry: 1.7, look: you }
  for (let i = 0; i < times; i++) { mood.react.y = .16; B.sy.v += 2.2; yield .17; mood.react.y = .02; yield .2 }
  hands.forEach(h => h.to = null)
}
function* no(times = 3, more = {}) { for (let i = 0; i < times * 2; i++) { mood.react = { up: .98, low: -.94, pupil: .24, ear: .9, width: .18, curve: -.03, look: you, ...more, turn: i % 2 ? .30 : -.30, hurry: 2.2 }; yield .12 } }

// Things it does at more than one place. Each ends with mood.react = null, and its own paws back on the edge.
const end = () => { hands.forEach(h => h.to = null); mood.react = null }
function* flat(look = you, seconds = 1.1) { mood.react = { up: .12, low: -.56, pupil: .38, ear: -.1, curve: -.03, width: .28, y: -.5, look, hurry: .8 }; yield seconds; blink(1.5); yield .7; end() }        // the look into the camera
function* palm(what, line) {       // can't look, and then has to
  mood.react = { ...SHOCK, y: -.40, look: what, hurry: 1.6 }; B.sy.v += 2; sound.gasp(); yield .55; hands.forEach(h => h.to = cover(h)); mood.react = { shut: 2, up: .02, low: -.02, arch: -.1, ear: -.9, y: -.34, curve: -.06, width: .22, lean: .05 }; yield 1.2
  if (line) say(line, 2.4); hands[1].to = cover(hands[1], 1); mood.react = { ...mood.react, shut: 0, up: .5, low: -.5, pupil: .3, look: what }; yield 1.1; end()
}
const finger1 = h => () => ({ x: me.home.x + B.x.x + h.side * .96 + Math.sin(me.now * 15) * .13, y: me.home.y + B.y.x + .06, z: 1.34, a: UP - Math.sin(me.now * 15) * .42, curl: 0, grip: 0 })

// ---------------------------------------------------------------- the game: it can't tell you which line it is. But it can look.
if ($('.box .nest')) {
  let bad = null, since = 0, isAsking = true, misses = 0, hasMet = false, isSure = false, glances = 0
  ledge('quiz', $('.box .nest'), {
    rest() { mood.base = PEEK },
    note(what, line) { since = me.now; if (what === 'round') { bad = line; isAsking = true; isSure = false } else if (what !== 'fine') isAsking = false },
    *come() {
      yield* pop(PEEK)
      if (!hasMet) { hasMet = true; yield .2; if (me.scene) { say('Found you.', 2.2); yield 1.8 } else { say('I know which one. I’m not allowed to say.', 4); yield 1.2 } }
      since = me.now
      for (;;) {
        yield rnd(1.6, 3); if (mood.react || mood.pet || mood.poke) continue
        // After a while it looks right at the bad line, and then it was nothing.
        if (isAsking && bad?.isConnected && me.now - since > 5) {
          mood.idle = { look: to(bad), up: .78, low: -.80, pupil: .33, y: -.52, hurry: 1.2 }; yield 1.05
          mood.idle = { look: you, up: .55, low: -.6, blush: .8 }; yield .55; if (!glances++) say('I didn’t say anything.', 2.4)
          mood.idle = { look: () => [me.home.x - 1.6, me.home.y + 2.4, 3.4], up: .86, low: -.7, pupil: .42, lean: .06, blush: .9 }; yield .9; blink(); mood.idle = null
        } else if (rnd() < .5) twitch(); else { mood.idle = { look: you }; yield .9; blink(); mood.idle = null }
      }
    },
    on: {
      round() { react(function* () { for (const x of [.1, .5, .8, .2, .6]) { mood.react = { look: to($('.box .lines'), x), up: .58, low: -.7 }; yield .24 } mood.react = null }) },
      // Somebody is about to wave it through.
      fine() { if (isAsking && !isSure) { isSure = true; react(function* () { yield* no(3, { y: -.45 }); mood.react = null }) } },
      caught() { react(function* () { yield* joy(); mood.react = { up: .30, low: -.36, curve: .14, width: .4, pupil: .44, y: -.30, ear: .2, blush: .6, look: to(bad) }; yield 1.5; mood.react = null }) },
      missed() {
        const n = misses++ % 3
        react(function* () {
          mood.react = { ...SHOCK, y: -.40, look: to(bad), hurry: 1.6 }; B.sy.v += 2; sound.gasp(); yield .55
          if (n === 0) { hands.forEach(h => h.to = cover(h)); mood.react = { shut: 2, up: .02, low: -.02, arch: -.1, ear: -.9, y: -.34, curve: -.06, width: .22, lean: .05 }; yield 1.5; hands[1].to = cover(hands[1], 1); mood.react = { ...mood.react, shut: 0, up: .5, low: -.5, pupil: .3, look: to(bad) }; yield 1.1 }
          else if (n === 1) { hands.forEach(h => h.to = under(h)); mood.react = { up: .1, low: -.1, y: GONE, lean: .5, hurry: 1.6, ear: -1 }; yield .5; sound.knock(); yield 1.3; hands.forEach(h => h.to = null); yield .3; mood.react = { up: .3, low: -.5, pupil: .3, ear: -.8, y: -.82, look: you }; yield 1.2 }
          else { mood.react = { up: .12, low: -.62, pupil: .36, ear: -.6, y: -.5, curve: -.05, look: you }; yield 1.3; yield* no(1, { up: .12, low: -.5, ear: -.6, hurry: .8 }); mood.react = { up: .12, low: -.62, pupil: .36, ear: -.6, look: to(bad) }; yield .8 }
          hands.forEach(h => h.to = null); mood.react = null })
      },
      done(got) { react(got > 3 ? function* () { yield* joy(4); mood.react = { ...GLAD, y: -.1, look: you }; yield 3; mood.react = null } : got ? function* () { mood.react = { up: .30, low: -.55, y: -.3, curve: .05, pupil: .44, look: you }; yield 2.4; mood.react = null } : function* () { hands.forEach(h => h.to = cover(h)); mood.react = { shut: 2, up: .02, low: -.02, arch: -.1, y: -.3, ear: -1 }; yield 2.6; hands.forEach(h => h.to = null); mood.react = null }) }
    }
  })
}

// ---------------------------------------------------------------- the small copy of the app (toys.js): it sits on top of the window and reads along
{
  const nest = $('.app .nest'); let what = nest, hasMet = false
  if (nest) ledge('app', nest, {
    rest() { mood.base = { ...PEEK, y: -.36, look: () => to(what)() } },
    note(event, e) { if (event === 'look' || event === 'asks') what = e },
    *come() {
      const see = () => what.isConnected ? to(what, .3)() : you()
      yield* pop({ ...PEEK, y: -.36, look: see })
      if (!hasMet) { hasMet = true; yield .5; say('That’s me, at work.', 2.6); mood.idle = { look: you, up: .5, low: -.5, blush: .8, y: -.4 }; yield 1.3; blink(); mood.idle = null }
      for (;;) { yield rnd(2.2, 4.5); if (mood.react || mood.pet || mood.poke) continue; if (rnd() < .6) twitch(); else { mood.idle = { look: you }; yield .8; blink(); mood.idle = null } }
    },
    on: {
      bad1() { react(function* () { mood.react = { ...SHOCK, y: -.36, look: to(what, .4), hurry: 1.5 }; B.sy.v += 1.6; sound.gasp(); yield .9; yield* flat(you, .8) }) },
      asks() { react(function* () { mood.react = { up: .7, low: -.72, pupil: .5, ear: .8, y: -.5, look: to(what) }; yield 1.2; end() }) },
      sent() { react(function* () { mood.react = { up: .5, low: -.5, nod: .22, y: -.5, look: you, hurry: 1.6 }; yield .2; mood.react.nod = -.06; yield .2; end() }) },
      said() { react(flat) },
      right() { react(function* () { mood.react = { up: .30, low: -.5, pupil: .36, y: -.5, look: () => [me.home.x + .4, me.home.y + 2.6, 3.2], ear: -.2, hurry: 1.1 }; yield .8; end() }) },   // rolls its eyes: it has heard that before
      fixed() { react(function* () { yield* joy(1); mood.react = { ...GLAD, y: -.2, look: you }; yield .9; end() }) },
      bad() { react(() => palm(to(what, .3), pick(['I can’t look.', 'I can’t edit. I wish I could.', 'Tell him again.']))) },
      todo() { react(function* () { mood.react = { up: .2, low: -.4, tilt: .1, lean: -.10, pupil: .32, y: -.45, look: to(what, .4) }; yield 1.1; yield* flat() }) },
      read() { react(function* () { mood.react = { shut: 2, y: -.5, nod: .2, curve: .1, hurry: 1.4 }; yield .22; mood.react.nod = -.04; yield .2; mood.react.nod = .16; yield .2; end() }) },
      no() { react(function* () { hands[1].to = finger1(hands[1]); mood.react = { up: .3, low: -.45, pupil: .36, y: -.12, curve: -.02, width: .3, look: you, lean: -.05 }; yield 1.7; end() }) },
      end(all) { react(all ? function* () { yield* joy(4); mood.react = { ...GLAD, y: -.1, look: you }; yield 2; end() } : flat) }
    }
  })
}

// ---------------------------------------------------------------- the size: behind 940 MB, looking down into it (the heap is in toys.js)
{
  const nest = $('.sizes .nest'), tiny = $('.little'); let isFull = false
  const down = () => point(nest.getBoundingClientRect().left + nest.clientWidth / 2, nest.getBoundingClientRect().bottom + 200)
  if (nest) ledge('size', nest, {
    rest() { mood.base = { ...CHIN, look: to(tiny) } },
    *come() {
      yield* pop({ ...CHIN, look: to(tiny), up: .80, low: -.78, pupil: .40, lean: .05, tilt: -.05 }); if (!isFull) { yield .5; say('That’s a lot of editing.', 2.4) }
      for (;;) { yield rnd(3, 5); if (mood.react || mood.pet || mood.poke) continue; if (rnd() < .5) twitch(); else { mood.idle = { look: you }; yield 1; blink(); mood.idle = null } }
    },
    on: {
      pour() { react(function* () { hands.forEach(h => h.to = () => ({ x: me.home.x + B.x.x + h.side * .34, y: me.home.y + B.y.x - .80 + Math.abs(Math.sin(me.now * 12 + h.side)) * .10, z: 1.3, a: DOWN + h.side * .25, curl: .15, grip: 0 })); mood.react = { up: .9, low: -.85, pupil: .5, y: .04, ear: .9, look: down, hurry: 1.5 }; for (let i = 0; i < 16; i++) { B.sy.v += .5; yield .15 } end() }) },
      full() { isFull = true; react(function* () { yield .2; mood.react = { ...GLAD, y: -.02, look: you, up: .5 }; say('121 fit. I ate the other 13.', 4.5); yield .5; yield* me.chew(5); mood.eat = null; yield 1.6; end() }) },
      boop() { react(function* () { mood.react = { up: .9, low: -.9, pupil: .5, ear: 1, y: .02, curve: .12, look: down }; B.sy.v += 1.4; yield .9; end() }) }
    }
  })
}

// ---------------------------------------------------------------- them or me: it would like to help
{
  const nest = $('.rivals .nest'); let what = nest, eaten = 0, hasMet = false
  const look = () => what?.isConnected ? to(what, .3)() : you()
  if (nest) ledge('rivals', nest, {
    rest() { mood.base = { ...CHIN, look: you } },
    *come() {
      yield* pop({ ...CHIN, look }); if (!hasMet) { hasMet = true; yield .5; say('I’m not jealous. Who said jealous?', 3.2); mood.idle = { look: you, up: .5, low: -.5, blush: .6 }; yield 1.6; mood.idle = null }
      for (;;) { yield rnd(2.4, 4.6); if (mood.react || mood.pet || mood.poke || mood.eat) continue; if (rnd() < .4) twitch(); else { mood.idle = { look: you }; yield .9; blink(); mood.idle = null } }
    },
    on: {
      look(e) { what = e },
      hope(e) { what = e; if (!mood.eat) react(function* () { mood.react = { up: .96, low: -.90, pupil: .66, ear: 1, curve: .12, width: .30, y: .02, look }; B.sy.v += .9; yield 30; end() }) },
      sigh() { if (!mood.eat) react(function* () { mood.react = { up: .30, low: -.62, pupil: .40, ear: -1, curve: -.05, width: .24, look: () => [me.home.x - 2, me.home.y - .4, 3] }; yield 1.3; end() }) },
      eat(row, gone) {
        what = row
        react(function* () {
          mood.eat = { up: .95, low: -.92, pupil: .6, curve: .05, width: .40, open: .10, ear: .9, y: .16, look: to(row, .42), hurry: 2.8 }; yield .07
          mood.eat = { ...mood.eat, open: .34, width: .42, y: .24, nod: -.12, sy: 1.06 }; yield .07; for (let i = 0; i < 15 && B.y.x < -.35; i++) yield .02   // it may still be on its way up
          const r = row.getBoundingClientRect(), x = r.left + r.width * .42 + scrollX - at.left, y = r.top + r.height / 2 + scrollY - at.top
          // The tongue sticks to the row, and the row comes along.
          const tongue = me.tongue = { k: 0, point: () => me.toWorld(x, y, me.WALL + .12), wave: rnd(-.6, .6) }; sound.slurp(); yield* over(.11, k => tongue.k = ease.out(k)); tongue.k = 1; yield .03; row.classList.add('caught'); yield .04
          const turn = pick([-1, 1]) * rnd(6, 14), hold = () => { const m = me.place(0, -.33 - B.open.x * .4, .95), c = tongue.point(), p = me.toPx(...m.map((v, i) => mix(v, c[i], tongue.k))), small = me.smooth(.62, .04, tongue.k); row.style.transform = `translate(${p[0] - x}px,${p[1] - y}px) rotate(${turn * small}deg) scale(${mix(1, .08, small)})` }
          // 940 MB don't come at the first pull.
          for (let i = eaten ? 3 : 0; i < 3; i++) { mood.eat = { ...mood.eat, up: .2, low: -.25, arch: .2, y: .34, nod: -.2, sy: 1.08, hurry: 3 }; sound.tap(); yield* over(.10, k => { tongue.k = 1 - .09 * ease.out(k) * (1 + i * .5); hold() }); mood.eat = { ...mood.eat, up: .6, y: .16, nod: 0, sy: .98 }; yield* over(.11, k => { tongue.k = 1 - .09 * (1 - ease.both(k)) * (1 + i * .5); hold() }) }
          mood.eat = { ...mood.eat, up: .95, low: -.92, arch: 0, y: .16, nod: -.06, sy: .98 }; yield* over(.25, k => { tongue.k = 1 - ease.in(k); hold() })
          me.tongue = null; eaten++; gone(); B.fat.v += .9; B.sy.v -= 2; crumbs(8); sound.munch(); mood.eat = { ...mood.eat, open: 0, y: -.02, hurry: 1.2 }
          yield* me.chew(7); say(eaten > 1 ? 'Tastes like Tab.' : 'Mmm. 940 MB.', 2.4); yield* me.swallow(); if (eaten > 1) { yield .5; yield* me.burp(); mood.eat = null; yield .4; say('Two editors in me, and I still can’t edit.', 4.5); yield* joy(2); mood.react = { ...GLAD, y: -.02, look: you }; yield 2 }
          mood.eat = null; end() })
      },
      more() { say('Mmpf!', 1.4) },
      keep() { react(function* () { say('Fine. I’ll be behind the window. Judging.', 4); mood.react = { up: .26, low: -.60, pupil: .36, ear: -1, curve: -.06, width: .24, y: -.3, look: you, hurry: .7 }; yield 2.2; mood.react = { ...mood.react, turn: .34, y: -.5, look: () => [me.home.x + 3, me.home.y, 2] }; yield 2.6; end() }) }
    }
  })
}

// ---------------------------------------------------------------- the questions: it knows the answers, and has feelings about some of them
{
  const nest = $('.asks .nest'), all = [...document.querySelectorAll('.asks details')]; let what = nest, hasMet = false
  const look = () => what?.isConnected ? to(what, .25)() : you()
  // Over its mouth
  const hush = h => () => ({ x: me.home.x + B.x.x + h.side * .14, y: me.home.y + B.y.x - .36, z: 1.36, a: UP - h.side * .9, curl: .1, grip: 0 })
  const FEELINGS = [
    () => { say('No.', 1.6); return no(3, { y: -.3 }) },
    function* () { const a = all[1].lastElementChild; for (let i = 0; i < 12; i++) { mood.react = { up: .56, low: -.7, pupil: .44, y: -.44, look: to(a, [.1, .35, .6, .85][i % 4]) }; yield i % 4 === 3 ? .22 : .3 } },
    function* () { mood.react = { up: .12, low: -.56, pupil: .38, ear: -.1, curve: -.03, width: .28, y: -.4, look: you, hurry: .8 }; yield 2.2; blink(1.6); yield .8 },
    function* () { hands.forEach(h => h.to = hush(h)); mood.react = { up: .9, low: -.8, pupil: .42, y: .04, ear: .6, look: you }; yield 2.6 },
    function* () { const aside = s => () => [me.home.x + s * 2.4, me.home.y + .2, 3]; mood.react = { ...SHOCK, y: -.36, puff: .3, look: you }; yield .5; for (const s of [-1, 1, -1]) { mood.react = { up: .8, low: -.8, pupil: .28, y: -.5, ear: .4, look: aside(s) }; yield .42 } say('Who’s asking?', 2); mood.react = { up: .5, low: -.5, pupil: .34, blush: 1, y: -.46, look: you }; yield 1.4 },
    function* () { say('One at a time.', 2.2); mood.react = { up: .40, low: -.56, pupil: .46, ear: -.9, curve: -.02, y: -.45, tilt: .06, look: you }; yield 2 },
    function* () { say('I work for vowels.', 3); yield* joy(2); mood.react = { ...GLAD, y: -.12, look: you }; yield 1.4 }
  ]
  if (nest) ledge('questions', nest, {
    rest() { mood.base = { ...PEEK, look: you } },
    *come() {
      yield* pop({ ...PEEK, y: -.44, look }); if (!hasMet) { hasMet = true; yield .4; say('Ask me anything. I\u00a0know nine answers.', 3.4); mood.idle = { look: you, up: .6, low: -.55 }; yield 1.6; mood.idle = null }
      for (;;) { yield rnd(2.4, 5); if (mood.react || mood.pet || mood.poke) continue; if (rnd() < .5) twitch(); else { mood.idle = { look: you }; yield .9; blink(); mood.idle = null } }
    },
    on: { open(i) { what = all[i].firstElementChild; react(function* () { yield* FEELINGS[i]?.() ?? []; end() }) }, hover(e) { what = e } }
  })
  all.forEach((d, i) => { d.addEventListener('toggle', () => { if (d.open) me.tell('questions', 'open', i) }); d.firstElementChild.addEventListener('pointerenter', e => me.tell('questions', 'hover', e.target)) })
}

// ---------------------------------------------------------------- pages to read: it sits on the cards and reads along
// The page says what it thinks of a card:   <div class="perch" data-say="He removed the lock." data-mood="palm">
document.querySelectorAll('.read .perch').forEach((card, i) => {
  const nest = card.querySelector('.nest'), lines = [...card.querySelectorAll('.added, .removed')], all = lines.length ? lines : [...card.querySelectorAll('li, tr, p')]; let what = all[0] || card, part = .2, hasMet = false
  const look = () => to(what, part)(), line = card.dataset.say
  const MOODS = { palm: () => palm(look), flat: () => flat(), no: function* () { yield* no(3, { y: -.45 }); end() }, glad: function* () { yield* joy(1); mood.react = { ...GLAD, y: -.3, look: you }; yield 1; end() }, doubt: function* () { mood.react = { up: .2, low: -.4, tilt: .1, lean: -.10, pupil: .32, y: -.45, look }; yield 1.3; yield* flat() } }
  ledge('card' + i, nest, {
    rest() { mood.base = { ...PEEK, look }; if (line) say(line, 1e9) },
    *come() {
      yield* pop({ ...PEEK, look })
      // Reads a line from left to right, then the next. Then it looks at you: did you read that?
      for (let n = 0; ; n++) {
        // The first time it’s quick about it, because you may be gone in a moment.
        for (const l of all.slice(0, hasMet ? 4 : 2)) { what = l; for (const x of hasMet ? [.08, .3, .55] : [.1, .5]) { part = x; yield hasMet ? rnd(.22, .34) : rnd(.16, .24) } }
        if (!hasMet) { hasMet = true; if (line) say(line, 4.5); const m = MOODS[card.dataset.mood]; if (m) react(m); else { mood.idle = { look: you, up: .5, low: -.55 }; yield 1.3; blink(); mood.idle = null } }
        yield rnd(3, 6); while (mood.react || mood.pet || mood.poke) yield .5
        if (rnd() < .6) twitch(); else { mood.idle = { look: you }; yield .9; blink(); mood.idle = null } yield rnd(2, 5)
      }
    }
  })
})

// ---------------------------------------------------------------- the door: the same creature once more, at the line that installs the app
const porch = $('.porch')
if (porch) {
  const outside = $('.outside'), home = () => me.home; let isIn = false, sighs = 0
  const folded = h => () => ({ x: home().x + B.x.x + h.side * .30, y: home().y + B.y.x - .98, z: 1.12, a: DOWN - h.side * .5, curl: .55, grip: 0 })
  const wave = () => ({ x: home().x + B.x.x + .84, y: home().y + B.y.x - .12, z: 1.3, a: UP + .1 + (calm ? .1 : Math.sin(me.now * 11) * .36), curl: 0, grip: 0 })
  // In the gap there is only room in front of its belly. And this is how it asks nicely.
  const peeping = () => ({ ...wave(), x: home().x + B.x.x + .34, y: home().y + B.y.x - .74 })
  const please = h => () => ({ x: home().x + B.x.x + h.side * .15, y: home().y + B.y.x - .80 + Math.sin(me.now * 9) * .025, z: 1.3, a: UP - h.side * .22, curl: .12, grip: 0 })
  const WAITS = ['It’s cold out here.', 'I won’t touch anything. I can’t.', 'I’m only 7 MB.', 'Take your time. I like watching.', 'I can see your other editor from here.', 'I brought my own eyes.']
  places.push({
    name: 'door', box: outside, room: porch, words: $('.porch .say'), zone: () => porch.getBoundingClientRect(),
    fit() {
      const r = outside.getBoundingClientRect(); at.left = r.left + scrollX; at.top = r.top + scrollY; at.W = outside.clientWidth; at.H = outside.clientHeight; at.wide = false; at.free = true
      me.hide(); at.ratio = clamp(Math.sqrt((me.fur?.pixels || 1.5e6) / (at.W * at.H)), .8, 2); me.resize()
      at.S = at.W / 2.45; at.k = at.S * me.D / (me.D - me.WALL); at.cx = at.W / 2; at.cy = at.H - at.S * 1.72; at.top1 = at.H + 9; at.hand = .9; at.kevin = [0, 0, 0, 0]; at.grips = []; at.ink = null
      me.home = { x: 0, y: (at.H / 2 - at.cy) / at.S }; lamp.at = [0, 60, .7]
    },
    rest() { porch.classList.add('open'); hands.forEach(h => h.to = folded(h)); mood.base = { ...GLAD, look: you }; hands[1].to = wave; say('It’s cold out here.') },
    *come() {
      hands.forEach(h => h.to = folded(h)); B.x.x = B.x.to = isIn ? 0 : 1.5; B.y.x = 0
      if (isIn) { mood.base = GLAD; yield .4; hands[1].to = wave; yield 1.4; hands[1].to = folded(hands[1]); return }
      // From the side into the gap, one eye first
      mood.base = { x: .36, lean: -.13, up: .56, low: -.56, pupil: .48, ear: -.3, blush: .5, curve: .03, width: .28 }
      if (!porch.matches('.ajar')) { yield .5; porch.classList.add('knocks'); sound.knock(); say('Knock knock.', 1.3); yield 1.5; porch.classList.add('ajar'); sound.creak(); yield 1.5 }
      blink(1, 2); yield .7; hands[1].to = peeping; say('Hi. It’s me again.'); yield 1.7; if (hands[1].to === peeping) hands[1].to = folded(hands[1])
      for (let i = 0; ; i++) { yield rnd(6, 9); if (!mood.story && !mood.pet && !mood.poke) { say(WAITS[i % WAITS.length], 3); if (i % 2) twitch(); else play(function* () { mood.idle = { look: you, up: .4, low: -.44, ear: -.7 }; yield 1.2; blink(); mood.idle = null }) } }
    }
  })
  // Somebody is about to copy the line ... and doesn't ... or does.
  const isHere = () => me.stage?.name === 'door'
  const hope = () => { if (!isHere() || isIn || calm) return; porch.classList.add('wider'); hands.forEach(h => h.to = please(h)); mood.story = { up: .96, low: -.90, pupil: .66, ear: 1, curve: .12, width: .30, x: .26, y: .05, lean: -.05, look: pointer }; B.sy.v += .8 }
  const sigh = () => { if (!isHere() || isIn || calm || !mood.story) return; porch.classList.remove('wider'); hands.forEach(h => h.to = folded(h)); play(function* () { mood.story = { up: .30, low: -.62, pupil: .40, ear: -1, curve: -.05, width: .24, x: .34, lean: -.15, look: () => spot(at.cx - at.S, at.H * .95) }; if (!sighs++) say('Oh. OK.', 1.6); yield 1.5; if (!isIn && !porch.classList.contains('wider')) mood.story = null }) }
  const welcome = text => {
    if (!isHere()) return; porch.classList.add('open'); say(text, 4); if (calm || isIn) return; isIn = true; me.acts.clear(); sound.creak()
    play(function* () {
      mood.base = GLAD; mood.story = { ...GLAD, up: .9, low: -.8, pupil: .62, ear: 1, open: .16, width: .42, curve: .16, look: you }; hands.forEach(h => h.to = () => ({ x: home().x + B.x.x + h.side * .86, y: home().y + B.y.x + .02, z: 1.3, a: UP - h.side * .3 + Math.sin(me.now * 14 + h.side) * .2, curl: 0, grip: 0 }))
      for (let i = 0; i < 3; i++) { mood.story.y = .16; B.sy.v += 2.4; yield .16; mood.story.y = 0; yield .24 }
      yield .5; mood.story = null; hands[0].to = folded(hands[0]); hands[1].to = wave; yield 1.3; hands[1].to = folded(hands[1]); blink()
      yield 7; say('Still here. Terminal is in Applications, under Utilities.', 5) })
  }
  for (const [s, text] of [['.copy', 'Yes! Now paste it into Terminal.'], ['.send', 'See you on your Mac.']]) { const b = $(s); for (const t of ['pointerenter', 'focus']) b.addEventListener(t, hope); for (const t of ['pointerleave', 'blur']) b.addEventListener(t, sigh); b.addEventListener('click', () => welcome(text)) }
}
}
