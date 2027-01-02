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
{
  let bad = null, since = 0, isAsking = true, misses = 0, hasMet = false, isSure = false
  const quiz = ledge('quiz', $('.box .nest'), {
    rest() { mood.base = PEEK },
    note(what, line) { since = me.now; if (what === 'round') { bad = line; isAsking = true; isSure = false } else if (what !== 'fine') isAsking = false },
    *come() {
      yield* pop(PEEK)
      if (!hasMet) { hasMet = true; yield .2; say('Found you.', 2.2); yield 1.8 }
      since = me.now
      for (;;) {
        yield rnd(1.6, 3); if (mood.react || mood.pet || mood.poke) continue
        // After a while it looks right at the bad line, and then it was nothing.
        if (isAsking && bad?.isConnected && me.now - since > 5) {
          mood.idle = { look: to(bad), up: .78, low: -.80, pupil: .33, y: -.52, hurry: 1.2 }; yield 1.05
          mood.idle = { look: you, up: .55, low: -.6, blush: .8 }; yield .55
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
    rest() { mood.base = { ...PEEK, look: () => to(what)() } },
    note(event, e) { if (event === 'look' || event === 'asks') what = e },
    *come() {
      const see = () => what.isConnected ? to(what, .3)() : you()
      yield* pop({ ...PEEK, y: -.44, look: see })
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

// ---------------------------------------------------------------- the size: on top of 940 MB, looking down at 7
const block = $('.sizes .nest')
if (block) {
  const tiny = $('.sizes .little')
  ledge('size', block, {
    rest() { mood.base = { ...CHIN, look: to(tiny) } },
    *come() {
      yield* pop({ ...CHIN, look: to(tiny, .5), up: .84, low: -.80, pupil: .40, lean: .05, tilt: -.05 }); yield .6; say('That’s a lot of editing.', 3)
      for (;;) { yield rnd(3, 5); if (mood.react || mood.pet || mood.poke) continue; if (rnd() < .5) twitch(); else { mood.idle = { look: you }; yield 1; blink(); mood.idle = null } }
    }
  })
}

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
