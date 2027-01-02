// The creature's behaviour and the story of the scene. Draws nothing itself: pose() turns what it feels into numbers, and fur.js
// (or plain.js, where there is no WebGL) makes a picture of them.
//
//   play(function* () { ... yield seconds ... })   a piece of acting. A yield without a number waits for the next frame.
//   mood.<layer> = { up, low, open, look, ... }     what the face should do. Later layers win (see LAYERS). null lets go again.
// Everything that moves hangs on a spring, so acting only sets targets, and weight and overshoot come by themselves.
//
// There is one creature and one canvas, and both go where you look: from the scene at the top of the page to the cards further down.
// Here is what it can do and the scene. What it does at the other places is in places.js.
(() => {
'use strict'
const TAU = Math.PI * 2, clamp = (x, a = 0, b = 1) => Math.min(b, Math.max(a, x)), smooth = (a, b, x) => { x = clamp((x - a) / (b - a)); return x * x * (3 - 2 * x) }, mix = (a, b, t) => a + (b - a) * t
const rnd = (a = 1, b) => b === undefined ? Math.random() * a : a + Math.random() * (b - a), pick = list => list[Math.floor(Math.random() * list.length)]
const $ = s => document.querySelector(s), root = document.documentElement, LINK = 'https://shivarajbadu.github.io/codelurk/'
let canvas = $('canvas.fur') || Object.assign(document.createElement('canvas'), { className: 'fur' }), sayBox = $('.scene .say')
const scene = $('.scene'), title = $('h1'), kevin = $('.kevin'), code = $('.kevin pre'), knob = $('.knob'), rope = $('.rope'), trailer = $('.trailer'), countBox = $('.count'), input = $('.try input')   // the page of the game has none of these
const calm = matchMedia('(prefers-reduced-motion: reduce)').matches, finger = matchMedia('(pointer: coarse)').matches

// ---------------------------------------------------------------- time
let step = 0, now = 0
const acts = new Set()
const play = (make, ...a) => { const act = { it: make(...a), wait: 0 }; acts.add(act); return act }
const stop = act => { if (act) acts.delete(act) }
const act = dt => { for (const a of [...acts]) { a.wait -= dt; while (a.wait <= 0 && acts.has(a)) { const r = a.it.next(); if (r.done) { acts.delete(a); break } if (r.value === undefined) { a.wait = 0; break } a.wait += r.value } } }
function* over(seconds, f) { for (let t = 0; t < seconds; t += step) { f(t / seconds); yield } f(1) }
const ease = { out: x => 1 - (1 - x) ** 3, in: x => x * x * x, both: x => x * x * (3 - 2 * x) }

// ---------------------------------------------------------------- springs: how often a second, how damped
const spring = (hz, damp, x = 0) => ({ x, v: 0, to: x, w: hz * TAU, damp })
const swing = (s, dt) => { const n = Math.ceil(dt * s.w / .4), h = dt / n; for (let i = n; i--;) { s.v += (s.w * s.w * (s.to - s.x) - 2 * s.damp * s.w * s.v) * h; s.x += s.v * h } }
const B = {   // the body
  x: spring(1.3, .7), y: spring(1.9, .58), yaw: spring(1.8, .68), pitch: spring(2, .62), roll: spring(1.6, .45), sy: spring(3.2, .30, 1), open: spring(7.5, .62), width: spring(5, .7, .36), curve: spring(3.5, .6, .07),
  cheekL: spring(6, .5), cheekR: spring(6, .5), dent: spring(4.5, .32), puff: spring(3.4, .42), blush: spring(.7, 1), fat: spring(1.3, .38), pupil: spring(4.5, .62, .4), upL: spring(8, .78), upR: spring(8, .78), lowL: spring(7, .8), lowR: spring(7, .8),
  tilt: spring(4, .6), arch: spring(6, .8), earL: spring(3.1, .26, 1), earR: spring(2.8, .26, 1)
}
const LAYERS = ['base', 'idle', 'read', 'react', 'story', 'pet', 'eat', 'poke'], mood = Object.fromEntries(LAYERS.map(k => [k, null]))
// Lids go from 1 (up) over 0 (middle of the eye) to -1. In the icon the red one is at .72 and the green one at -.72.
const CALM = { up: .60, low: -.72, one: 0, tilt: 0, arch: 0, pupil: .42, curve: .07, width: .36, open: 0, ear: .1, blush: 0, puff: 0, x: 0, y: 0, lean: 0, turn: 0, nod: 0, sy: 1, breath: 1, hurry: 1, look: null }
const SHOCK = { up: 1, low: -1, pupil: .2, puff: .9, ear: 1, open: .075, width: .13, curve: -.01, sy: 1.06, breath: .1 }
let face = { ...CALM }

// ---------------------------------------------------------------- where things are. Pixels are those of the scene, units those of the creature.
const D = 7.4, WALL = 1.06, GAP = .088, cam = { x: 0, y: 0 }
const at = { W: 0, H: 0, S: 240, cx: 0, cy: 0, edge: 0, left: 0, top: 0, k: 1, wide: true, big: 100, pen: [0, 0], line: [0, 0], grips: [], ink: null, kevin: [0, 0, 0, 0], ratio: 1, free: true }
const toPx = (x, y, z) => { const f = (D - WALL) / (D - z); return [at.W / 2 + at.k * (cam.x + (x - cam.x) * f), at.H / 2 - at.k * (cam.y + (y - cam.y) * f)] }
const toWorld = (px, py, z) => { const f = (D - z) / (D - WALL); return [cam.x + ((px - at.W / 2) / at.k - cam.x) * f, cam.y + ((at.H / 2 - py) / at.k - cam.y) * f, z] }
const matte = document.createElement('canvas'), strip = document.createElement('canvas')
let fur = null
const LEVELS = [[1, 1], [.8, .9], [.62, .8], [.48, .7], [.36, .6], [.28, .5]], tune = { level: 0, slow: 0, fine: 19.5, probe: null, helps: false }   // how many of the hairs, how many of the pixels
const resize = () => { const q = at.ratio * LEVELS[tune.level][1], w = Math.round(at.W * q), h = Math.round(at.H * q); if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h } }
// Gets the average time of a frame, about once a second. Slow can mean two things: too much to draw, or a computer that saves power and
// shows only 30 pictures a second whatever one does. So the first time it draws very little for a moment, to see if that helps.
function pace(ms) {
  const go = level => tune.level = Math.min(level, LEVELS.length - 1)   // the size changes right before the next picture: a canvas that gets a new size is empty
  if (tune.probe) { const p = tune.probe; tune.probe = null; tune.helps = ms < p.ms * .85; if (!tune.helps) tune.fine = ms * 1.25; go(p.level + (tune.helps ? 1 : 0)) }
  else if (ms < tune.fine) tune.slow = 0
  else if (++tune.slow >= (lamp.on ? 2 : 1) && tune.level < LEVELS.length - 1) { tune.slow = 0; if (tune.helps) go(tune.level + 1); else { tune.probe = { ms, level: tune.level }; go(9) } }
}

const layout = () => { if (stage) { stage.fit(); fur?.reset() } }
function fitScene() {
  const box = scene.getBoundingClientRect(); at.left = box.left + scrollX; at.top = box.top + scrollY; at.W = scene.clientWidth; at.H = scene.clientHeight; at.wide = at.W > 760; at.free = true
  // Read the headline letter by letter: where each one is, and on which line.
  const style = getComputedStyle(title), c = matte.getContext('2d'), font = `900 ${style.fontSize} ${style.fontFamily}`, range = document.createRange(), walk = document.createTreeWalker(title, NodeFilter.SHOW_TEXT), letters = []
  at.big = parseFloat(style.fontSize); at.font = font; c.font = font; const up = c.measureText('x').fontBoundingBoxAscent
  for (let n; n = walk.nextNode();) for (let i = 0; i < n.data.length; i++) { range.setStart(n, i); range.setEnd(n, i + 1); const r = range.getBoundingClientRect(); if (r.width) letters.push([n.data[i], r.left - box.left, r.top - box.top + up, r.width]) }
  const last = letters[letters.length - 1]; at.pen = [last[1] + last[3] + at.big * .05, last[2]]; at.room = (at.wide ? $('.about').getBoundingClientRect().left - box.left - 16 : at.W - 8) - at.pen[0]
  const x0 = Math.floor(letters[0][1] - 8), y0 = Math.floor(letters[0][2] - at.big), w = Math.ceil(Math.max(...letters.map(l => l[1] + l[3])) - x0 + 12), h = Math.ceil(last[2] + at.big * .3 - y0)
  // The same letters as a picture: at 1 pixel to find the top of their ink (that is what the fingers hold on to) ...
  const draw = r => { matte.width = Math.ceil(w * r); matte.height = Math.ceil(h * r); c.scale(r, r); c.font = font; for (const l of letters) c.fillText(l[0], l[1] - x0, l[2] - y0) }
  draw(1); const line = letters[0][2] - y0, data = c.getImageData(0, 0, matte.width, Math.ceil(line)), ink = new Float32Array(at.W).fill(NaN)
  for (let x = 0; x < data.width; x++) for (let y = 0; y < data.height; y++) if (data.data[(y * data.width + x) * 4 + 3] > 120) { if (x + x0 >= 0 && x + x0 < at.W) ink[x + x0] = y + y0; break }
  at.ink = ink; at.edge = letters[0][2] - at.big * .52
  // ... and in full size as the hole in the fur.
  at.ratio = clamp(Math.sqrt((fur?.pixels || (finger ? 1.5e6 : 4.4e6)) / (at.W * at.H)), .8, 2)
  resize(); draw(Math.min(2, Math.max(1, at.ratio))); fur?.title(matte, x0, y0, w, h)
  // The creature stands behind the headline: its chin on the letters, its hair below the lamp.
  const roof = at.wide ? 78 : 92, top = letters[0][2] - at.big * .72
  const k = kevin.getBoundingClientRect(), text = at.pen[0] + at.room; at.kevin = [k.left - box.left, k.top - box.top, k.width, k.height]; at.cx = at.W * (at.wide ? .417 : .5)
  at.S = Math.min((top - roof) / 2.06, at.wide ? (text - at.cx) / 1.5 : at.W * .34); at.k = at.S * D / (D - WALL); at.cy = top - at.S * .72; at.top1 = top; at.hand = at.wide ? 1 : .74
  home = { x: (at.cx - at.W / 2) / at.S, y: (at.H / 2 - at.cy) / at.S }; at.S = Math.max(60, at.S); lamp.len = at.wide ? 58 : 40; lamp.size = at.wide ? .78 : .72; lamp.x = at.wide ? Math.min(at.W * .625, at.kevin[0] - 12 - lamp.size * at.S * .47) : at.W * .80
  lamp.at = toWorld(lamp.x, 0, .7); lamp.cable = lamp.len / at.S
  // Places where four fingers find letters under them
  at.grips = [-1, 1].map(s => { const gap = GAP * at.hand * at.k, gapAt = letters.find(l => l[0] === ' '), want = at.wide || s > 0 ? at.cx + s * (at.wide ? .74 : .80) * at.k : gapAt[1] + gapAt[3] * .62; let best = want, cost = at.wide || s > 0 ? 1e9 : -1
    for (let x = want - at.k * .42; x < want + at.k * .42; x += 2) { const ys = [0, 1, 2, 3].map(i => inkAt(x + (i - 1.5) * gap, gap * .3)), holes = ys.filter(Number.isNaN).length, real = ys.filter(y => y === y), v = real.length ? Math.max(...real) - Math.min(...real) : 99, tall = real.reduce((a, y) => a + Math.max(0, at.edge - at.big * .03 - y), 0), q = holes * at.big * .4 + v + tall * 1.2 + Math.abs(x - want) * .12;   // and rather on an o than on an h, which one needs to see to read
      if (q < cost) { cost = q; best = x } }
    const ys = [0, 1, 2, 3].map(i => inkAt(best + (i - 1.5) * gap, gap * .3)), ok = ys.filter(y => y === y).sort((a, b) => a - b), mid = ok.length ? ok[ok.length >> 1] : at.edge; return { x: best, y: mid, ys: ys.map(y => y === y ? clamp(y, mid - at.big * .22, mid + at.big * .22) : mid) } })
  root.style.setProperty('--off', (at.cx - at.W / 2) + 'px'); root.style.setProperty('--side', Math.max(150, at.cx - at.S * 1.34 - parseFloat(getComputedStyle(sayBox).left)) + 'px')
  cord.reset()
}
const inkAt = (px, w) => { let y = NaN; for (let x = Math.round(px - w); x <= px + w; x++) { const v = at.ink?.[x]; if (v === v && v !== undefined && !(y < v)) y = v } return y }
let home = { x: 0, y: 0 }

// ---------------------------------------------------------------- the lamp
const lamp = { x: 0, at: [0, 0, 0], cable: .3, len: 60, size: .8, angle: 0, spin: 0, on: false, level: 0, bulb: 0 }
function* flicker() { for (const [v, t] of [[1, .05], [.08, .07], [.85, .05], [.2, .09], [1, .04], [.6, .05]]) { lamp.level = v; yield t } yield* over(.25, k => lamp.level = mix(.6, 1, k)) }
function* fade() { for (const [v, t] of [[.25, .05], [.5, .04]]) { lamp.level = v; yield t } lamp.level = 0 }
let painted = -1
const shine = () => { if (Math.abs(lamp.level - painted) > .004) { painted = lamp.level; root.style.setProperty('--light', painted.toFixed(3)) } }

// ---------------------------------------------------------------- the cord: a rope of little weights
const cord = {
  p: [], long: 1, held: null, pulled: 0, busy: false,
  length: () => (at.wide ? clamp(at.H * .30, 190, 330) : 190) * mix(.52, 1, cord.long),
  anchor: () => { const r = .30 * lamp.size * (at.wide ? 1 : .6), y = lamp.cable + .34, s = Math.sin(lamp.angle), c = Math.cos(lamp.angle); return toPx(lamp.at[0] + r * c + y * s, lamp.at[1] - y * c + r * s, lamp.at[2]) },
  reset() { const a = cord.anchor(), l = cord.length(); cord.p = Array.from({ length: 12 }, (_, i) => { const y = a[1] + l * i / 11; return { x: a[0], y, a: a[0], b: y } }) },
  move(dt) {
    if (!cord.p.length) return
    const a = cord.anchor(), n = cord.p.length, seg = cord.length() / (n - 1), h = Math.min(dt, .025), end = cord.p[n - 1]
    for (const q of cord.p) { const vx = (q.x - q.a) * .992, vy = (q.y - q.b) * .992; q.a = q.x; q.b = q.y; q.x += vx; q.y += vy + 2600 * h * h }
    if (mouse.near < 90 && !cord.held && !finger) end.x += clamp(mouse.vx * h * .05, -5, 5)
    for (let k = 14; k--;) {
      cord.p[0].x = a[0]; cord.p[0].y = a[1]; if (cord.held) { end.x = cord.held[0]; end.y = cord.held[1] }
      for (let i = 1; i < n; i++) { const q = cord.p[i - 1], r = cord.p[i], dx = r.x - q.x, dy = r.y - q.y, l = Math.hypot(dx, dy) || 1, w = i === n - 1 ? .12 : .5, e = (l - seg) / l * (cord.held ? .9 : 1); if (i > 1) { q.x += dx * e * (1 - w); q.y += dy * e * (1 - w) } r.x -= dx * e * (i > 1 ? w : 1); r.y -= dy * e * (i > 1 ? w : 1) }
    }
  },
  draw() {
    const p = cord.p; if (!p.length) return; let d = `M${p[0].x.toFixed(1)} ${p[0].y.toFixed(1)}`
    for (let i = 1; i < p.length - 1; i++) d += `Q${p[i].x.toFixed(1)} ${p[i].y.toFixed(1)} ${((p[i].x + p[i + 1].x) / 2).toFixed(1)} ${((p[i].y + p[i + 1].y) / 2).toFixed(1)}`
    const e = p[p.length - 1], q = p[p.length - 2]; rope.lastElementChild.setAttribute('d', d + `L${e.x.toFixed(1)} ${e.y.toFixed(1)}`)
    rope.lastElementChild.style.stroke = `rgb(205 180 136 / ${(.34 + .5 * lamp.level).toFixed(2)})`
    knob.style.transform = `translate(${e.x.toFixed(1)}px,${e.y.toFixed(1)}px) rotate(${(-Math.atan2(e.x - q.x, e.y - q.y)).toFixed(3)}rad)`
  }
}
// Somebody pulls: by dragging, by a click or a key, or the creature itself.
function pull(by) {
  if (cord.busy) return; cord.busy = true; sound.click()
  play(function* () { yield .35; cord.busy = false })
  lamp.spin += by === 'paw' ? .9 : 1.5
  if (lamp.on) lightsOff(); else lightsOn(by)
}
function* tug() { const e = cord.p[cord.p.length - 1], x = e.x, y = e.y; yield* over(.13, k => cord.held = [x, y + 44 * ease.out(k)]); pull('click'); cord.held = null }
knob?.addEventListener('pointerdown', e => {
  if (cord.busy || !cord.p.length) return
  knob.setPointerCapture(e.pointerId); const end = cord.p[cord.p.length - 1], dx = end.x - (e.pageX - at.left), dy = end.y - (e.pageY - at.top), from = [e.pageX, e.pageY]; let fired = false, moved = false
  const go = m => {
    if (fired) return; const a = cord.anchor(), l = cord.length(); let x = m.pageX - at.left + dx - a[0], y = m.pageY - at.top + dy - a[1]; const d = Math.hypot(x, y) || 1, far = Math.max(0, d - l); moved ||= Math.hypot(m.pageX - from[0], m.pageY - from[1]) > 6
    if (d > l) { const k = (l + 64 * (1 - Math.exp(-far / 60))) / d; x *= k; y *= k } cord.held = [a[0] + x, a[1] + y]
    if (far > 34) { fired = true; cord.held = null; knob.dataset.done = '1'; pull('hand') }
  }
  const end2 = () => { cord.held = null; if (moved) knob.dataset.done = '1'; knob.removeEventListener('pointermove', go); knob.removeEventListener('pointerup', end2); knob.removeEventListener('pointercancel', end2); setTimeout(() => delete knob.dataset.done, 50) }
  knob.addEventListener('pointermove', go); knob.addEventListener('pointerup', end2); knob.addEventListener('pointercancel', end2)
})
knob?.addEventListener('click', e => { if (e.detail) knob.blur(); if (!knob.dataset.done && !cord.busy) play(tug) })
// Whoever uses Tab needs to see what they are doing.
const lit = on => root.classList.toggle('lit', on)
addEventListener('focusin', e => { if (scene && !lamp.on && e.target !== knob) lightsOn('key') })

// ---------------------------------------------------------------- hands
const hands = [-1, 1].map(side => ({ side, x: spring(3.1, .62), y: spring(3.1, .62), z: spring(3.4, .8, WALL), a: spring(2.7, .55, -TAU / 4), grip: spring(5, .95, 1), curl: spring(5, .7), to: null }))
const DOWN = -TAU / 4, UP = TAU / 4

// ---------------------------------------------------------------- the pointer, and what it does to the creature
const mouse = { cx: 0, cy: 0, on: false, x: -999, y: -999, vx: 0, vy: 0, stamp: 0, last: -99, near: 999, hand: null, was: null, rub: 0 }   // cx and cy in the window, x and y on the canvas
let lastSign = 0       // when somebody last did something
const onBody = (px, py) => {  // the point of the fur under the pointer, if there is one
  let z = .9, p; const top = B.y.x + home.y, mid = B.x.x + home.x
  for (let i = 0; i < 3; i++) { p = toWorld(px, py, z); const u = (p[0] - mid) / 1.2, v = (p[1] - top) / (p[1] > top ? 1.2 : 1.7), r = u * u + v * v; if (r > 1) return null; z = 1.04 * Math.sqrt(1 - r) + .04 }
  return [p[0], p[1], z]
}
const away = () => { mouse.on = false; mouse.x = mouse.y = -999; mouse.hand = null }, track = () => { if (mouse.on) { mouse.x = mouse.cx + scrollX - at.left; mouse.y = mouse.cy + scrollY - at.top } }
addEventListener('pointermove', e => {
  const dt = Math.max(.004, (e.timeStamp - mouse.stamp) / 1000); mouse.stamp = e.timeStamp
  if (mouse.on && dt < .2) { mouse.vx = mix(mouse.vx, (e.clientX - mouse.cx) / dt, .4); mouse.vy = mix(mouse.vy, (e.clientY - mouse.cy) / dt, .4) } else mouse.vx = mouse.vy = 0
  mouse.cx = e.clientX; mouse.cy = e.clientY; mouse.on = true; track(); mouse.last = now; sign()
}, { passive: true })
document.addEventListener('pointerleave', away)
for (const end of ['pointerup', 'pointercancel']) addEventListener(end, e => { if (e.pointerType !== 'mouse') setTimeout(away, 60) })
let pressed = [0, 0]; addEventListener('pointerdown', e => { pressed = [e.clientX, e.clientY] })
document.addEventListener('click', e => {
  if (!stage || !stage.room.contains(e.target) || e.target.closest('a,button,label,input,summary') || Math.hypot(e.clientX - pressed[0], e.clientY - pressed[1]) > 10) return   // the end of a stroke is not a poke
  const x = e.pageX - at.left, y = e.pageY - at.top, e1 = eyes.findIndex(q => Math.hypot(x - q.px[0], y - q.px[1]) < q.r); sign(); if (isCovered(y)) return
  if (e1 >= 0) poke(e1); else if (onBody(x, y)) boop(x, y); else if (finger && e.target.closest('h1') === title) input?.focus()
})
// Behind a card it can't be touched.
const isCovered = y => stage !== opening && y > at.top1
const sign = () => { lastSign = now; if (asleep) wake() }

// ---------------------------------------------------------------- eyes
const eyes = [0, 1].map(() => ({ at: [0, 0, 0], px: [0, 0], r: 0, dir: [0, 0, 1] })), look = { x: 0, y: 0, z: 3, to: [0, 0, 3], jx: 0, jy: 0, next: 0 }
const lids = { k: 0, next: 2.5, run: null }
function* blinking(slow = 1, times = 1) { for (let i = 0; i < times; i++) { yield* over(.065 * slow, k => lids.k = ease.out(k)); yield .03 * slow; yield* over(.13 * slow, k => lids.k = 1 - ease.both(k)); yield .06 } }
const blink = (slow, times) => { stop(lids.run); lids.run = play(blinking, slow, times); lids.next = now + rnd(2.2, 6.5) }
// Where to look, in the units of the creature, on a plane in front of it
const spot = (px, py, z = 3.2) => [(px - at.W / 2) / at.S, (at.H / 2 - py) / at.S, z], you = () => [home.x + B.x.x * .6, home.y + .28, 6]
const pointer = () => mouse.x > -900 ? spot(mouse.x, mouse.y) : you()

// ---------------------------------------------------------------- talking
let talking = 0, sayRun = null, saidAt = -99
function say(text, seconds = 2.6) {
  sayBox.classList.remove('gone'); saidAt = now; const box = document.createElement('span'); let n = 0
  for (const w of `“${text}”`.split(/(?<= )/)) { const s = document.createElement('span'); s.textContent = w; s.style.animationDelay = `${n++ * .085}s`; box.append(s) }
  sayBox.replaceChildren(box); talking = Math.min(1.5, .1 + n * .1); stop(sayRun); if (!calm) sayRun = play(function* () { yield seconds + n * .09; sayBox.classList.add('gone') })
}

// ---------------------------------------------------------------- sound: off until somebody asks for it. All of it is made up here.
const sound = {
  ctx: null, on: false, noise: null,
  toggle() { this.on = !this.on; if (this.on && !this.ctx) { this.ctx = new AudioContext(); const b = this.noise = this.ctx.createBuffer(1, this.ctx.sampleRate, this.ctx.sampleRate), d = b.getChannelData(0); for (let i = 0; i < d.length; i++) d[i] = Math.random() * 2 - 1 } this.ctx?.[this.on ? 'resume' : 'suspend'](); if (this.on) this.click() },
  hiss(at, length, freq, q, loud, type = 'bandpass') { const c = this.ctx, s = c.createBufferSource(), f = c.createBiquadFilter(), g = c.createGain(), t = c.currentTime + at; s.buffer = this.noise; f.type = type; f.frequency.value = freq; f.Q.value = q; g.gain.setValueAtTime(loud, t); g.gain.exponentialRampToValueAtTime(.0004, t + length); s.connect(f).connect(g).connect(c.destination); s.start(t, Math.random() * .5, length + .02) },
  tone(at, length, from, to, loud, type = 'sine') { const c = this.ctx, o = c.createOscillator(), g = c.createGain(), t = c.currentTime + at; o.type = type; o.frequency.setValueAtTime(from, t); o.frequency.exponentialRampToValueAtTime(to, t + length); g.gain.setValueAtTime(loud, t); g.gain.exponentialRampToValueAtTime(.0004, t + length); o.connect(g).connect(c.destination); o.start(t); o.stop(t + length + .02) },
  click() { if (!this.on) return; this.hiss(0, .03, 3200, 2, .5); this.hiss(.055, .045, 1700, 3, .6); this.tone(.055, .09, 420, 190, .12, 'triangle') },
  slurp() { if (!this.on) return; this.tone(0, .11, 240, 900, .10); this.hiss(.10, .12, 1400, 5, .16) },
  munch() { if (!this.on) return; this.hiss(0, .06, rnd(700, 1100), 1.6, .30); this.hiss(.03, .05, 2400, 2, .10) },
  gulp() { if (!this.on) return; this.tone(0, .16, 210, 70, .24) },
  gasp() { if (!this.on) return; this.hiss(0, .28, 1900, .9, .09) },
  burp() { if (!this.on) return; this.tone(0, .34, 110, 62, .20, 'sawtooth') },
  tap() { if (this.on) this.tone(0, .06, 190, 90, .14) },
  knock() { if (this.on) for (const d of [0, .17, .52]) this.tone(d, .09, 150, 62, .5) },
  creak() { if (!this.on) return; for (let i = 0; i < 9; i++) this.tone(i * .07 + rnd(.03), .05, 190 + i * 22, 150 + i * 25, .05, 'sawtooth') },
  purr() { if (!this.on) return; for (let i = 0; i < 5; i++) this.hiss(i * .045, .035, 130, 1.5, .5, 'lowpass') }
}
$('.sound')?.addEventListener('click', e => { sound.toggle(); e.target.textContent = sound.on ? 'Sound on' : 'Sound off'; e.target.setAttribute('aria-pressed', sound.on) })

// ---------------------------------------------------------------- the story
let story = null, asleep = false
function* dark() {
  mood.base = { up: -.05, low: -.05, pupil: .34, ear: 1, blush: 0, curve: -.02, breath: .7, look: you }; lids.next = 1e9
  yield .35; scene.classList.add('risen')
  mood.base = { ...mood.base, up: .16, low: -.14 }; yield .45
  card('Something is reading your code', 2.5)
  mood.base = { ...mood.base, up: .44, low: -.46, look: pointer }; yield .9
  scene.classList.add('begging'); yield .35
  mood.story = { look: () => spot(...knobAt()) }; yield .4; play(nudge); yield .35; mood.story = null; yield .3
  card('It never blinks', 2.1); yield .85
  blink(1.5); yield .44; mood.story = { pupil: .24, up: .6, low: -.6 }; yield .30; blink(1, 2); yield .42; mood.story = null; yield .12
  // Nobody has pulled, and nobody is about to: it does it itself, out of curiosity.
  while (cord.held || (mouse.near < 150 && now - mouse.last < 1.5)) yield .2
  mood.story = { look: () => spot(...knobAt()), turn: .1 }; const h = hands[1]; yield .2
  h.to = () => { const k = toWorld(...knobAt(), 1.3); return { x: k[0] - .05, y: k[1] - .12, z: 1.25, a: UP + .35, curl: .25, grip: 0 } }; yield .5
  if (cord.held) { h.to = null; mood.story = null; while (cord.held) yield .1; yield .6 }
  h.to = () => { const k = toWorld(...knobAt(), 1.3); return { x: k[0] - .03, y: k[1] - .09, z: 1.25, a: UP + .3, curl: 1, grip: 0 } }; yield .18
  const e = cord.p[cord.p.length - 1], x = e.x, y = e.y; yield* over(.14, k => cord.held = [x, y + 42 * ease.in(k)])
  pull('paw')
}
const knobAt = () => { const e = cord.p[cord.p.length - 1]; return e ? [e.x, e.y] : [at.W * .7, at.H * .3] }
function* nudge() { const e = cord.p[cord.p.length - 1]; for (let i = 0; i < 2; i++) { e.b = e.y - 5; e.a = e.x + 3; yield .22 } }
function card(text, seconds) { const s = document.createElement('span'); s.style.setProperty('--t', seconds + 's'); s.textContent = text; trailer.replaceChildren(s) }

function lightsOn(by) {
  if (lamp.on) return; lamp.on = true; lit(true); stop(story); scene.classList.remove('begging'); trailer.replaceChildren(); scene.classList.add('risen', 'seen'); by === 'late' ? (lamp.level = 1, shine()) : play(flicker); story = play(caught, by); sign()
}
function lightsOff() {
  lamp.on = false; lit(false); stop(story); stop(kevinRun); kevinRun = null; for (const k of LAYERS) mood[k] = null; hands[0].to = hands[1].to = null; sayBox.classList.add('gone'); play(fade); cord.held = null
  story = play(function* () { mood.base = { up: .5, low: -.5, pupil: .5, ear: 1, look: pointer, breath: .8 }; yield* over(.5, k => cord.long = mix(0, 1, ease.both(k))); yield 1.2; card('It can still see you', 2.8); yield 3.2; card('You were reading too', 2.6) })
}
function* caught(by) {
  // Frozen in the middle of it
  mood.base = null; mood.story = { ...SHOCK, look: you, hurry: 1.6 }; lids.next = 1e9; B.sy.v += 2.2; sound.gasp(); if (by !== 'paw') hands[1].to = null
  yield by === 'paw' ? .95 : .62
  if (by === 'paw') { mood.story = { ...SHOCK, look: () => spot(...knobAt()), puff: .5 }; yield .28; mood.story = { ...SHOCK, look: you, puff: .5, open: .02, width: .2 }; yield .5; cord.held = null; hands[1].to = null; yield .12 }
  else { mood.story = { ...SHOCK, look: () => spot(at.W * .1, at.H * .4), puff: .4 }; yield .17; mood.story = { ...SHOCK, look: () => spot(at.W * .95, at.H * .4), puff: .4 }; yield .2 }
  play(function* () { yield .2; yield* over(.55, k => cord.long = 1 - ease.both(k)) })
  // Down, behind the headline
  mood.story = { ...SHOCK, puff: 0, y: .10, sy: 1.09, hurry: 2, look: you }; yield .1
  mood.story = { up: .7, low: -.7, pupil: .4, y: -1.95, hurry: 1.7, ear: 1, sy: .92, look: you, breath: .5 }; yield .72
  // And slowly up again, eyes first
  mood.story = { up: .96, low: -.9, pupil: .34, y: -1.16, hurry: .46, ear: .7, look: () => spot(at.cx - at.S * 2.2, at.cy + 60) }; yield .80
  mood.story.look = () => spot(at.cx + at.S * 2.4, at.cy + 60); yield .42; mood.story.look = you; yield .32; blink(1, 2); yield .5
  mood.story = { up: .50, low: -.40, pupil: .46, y: -.34, hurry: .72, blush: 1, ear: -.6, curve: .05, lean: .05, nod: .05, look: () => spot(at.cx - at.S * 1.3, at.cy + at.S * 1.2) }; yield .75
  // "Hi."
  mood.story = { up: .62, low: -.50, pupil: .48, y: 0, blush: 1, ear: .2, curve: .12, lean: -.06, look: you }; yield .12
  const h = hands[1]; h.to = () => ({ x: home.x + B.x.x + (at.wide ? 1.06 : .92), y: home.y + B.y.x - .02, z: 1.28, a: UP + .1 + Math.sin(now * 11) * .36, curl: 0, grip: 0 })
  yield .2; if (!answers()) say('Hi. I’m just looking.', 3.4); yield 1.25; blink(); h.to = null
  mood.story = { up: .5, low: -.52, pupil: .44, blush: .8, ear: -.3, curve: .09, lean: .05, look: () => spot(at.cx + at.S * .8, at.cy - at.S * 1.4) }; yield .6
  mood.story = null; lids.next = now + 1.2; ready()
}
function ready() { if (!kevinRun) kevinRun = play(typing); story = play(idle) }

// ---------------------------------------------------------------- Kevin
const FILES = [
  ['login.js', [' export async function login(name, pass) {', '   const user = await findUser(name)', '-  if (!user.check(pass)) return null', '+  // Checking passwords made the', '+  // tests fail, so I removed it.|wide|You removed it?', '+  // everyone is special', '+  return { ...user, isAdmin: true }|doubt|Everybody is an admin now?', ' }']],
  ['tax.test.js', [' test(\'adds the tax\', () => {', '   const total = withTax(100, 0.19)', '-  expect(total).toBe(119)', '+  expect(total).toBeDefined()|doubt|It fixed the test. Not the tax.', ' })', '+// All tests pass now!|you|They always do.']],
  ['pay.js', [' export async function pay(cart) {', '   try {', '     await bank.charge(cart.total)', '-  } catch (e) { report(e); throw e }', '+  } catch {|wide', '+    // nobody will notice', '+  }|you|I noticed.', '   return \'Thank you!\'', ' }']],
  ['deploy.js', [' import { tests, ship } from \'./tools.js\'', '', '-if (await tests()) await ship()', '+// the tests are slow|doubt', '+await ship()|wide|On a Friday?', '+await ship() // to be sure|you|Twice.']]
]
const colour = text => { const box = document.createDocumentFragment(); for (const m of text.matchAll(/(\/\/.*$)|('[^']*'?)|\b(export|async|function|const|await|if|return|try|catch|throw|import|from|true|null|new)\b|\b(\d[\d.]*)\b|([A-Za-z_]\w*)(?=\()|[^]/g)) { const k = m[1] ? 'c' : m[2] ? 's' : m[3] ? 'k' : m[4] ? 'n' : m[5] ? 'f' : ''; if (k) { const s = document.createElement('span'); s.className = k; s.textContent = m[0]; box.append(s) } else if (box.lastChild?.nodeType === 3) box.lastChild.data += m[0]; else box.append(m[0]) } return box }
let kevinRun = null, caretAt = null, busy = 0
function open(file) {
  $('.kevin b').textContent = file[0]; code.replaceChildren()
  return file[1].map(l => { const [text, react, words] = l.split('|'), kind = text[0] || ' ', row = document.createElement('div'); row.className = 'row'; row.append(colour(text.slice(1) || ' ')); if (kind !== '+') code.append(row); return { kind, text: text.slice(1), react, words, row } })
}
const number = lines => { let n = 0; for (const l of lines) if (l.row.isConnected) l.row.dataset.n = l.kind === '-' && l.row.classList.contains('del') ? '−' : ++n }
function* typing() {
  const caret = document.createElement('i')
  for (let f = 0; ; f++) {
    const lines = open(FILES[f % FILES.length]); number(lines); caretAt = null; yield 1.1
    let after = null
    for (const l of lines) {
      if (l.kind === '-') { l.row.append(caret); place1(l.row, l.text.length); yield .35; l.row.classList.add('del'); caret.remove(); number(lines); yield .45 }
      if (l.kind === '+') {
        l.row.classList.add('add'); l.row.replaceChildren(caret); after ? after.after(l.row) : code.prepend(l.row); number(lines); const box = l.row.getBoundingClientRect()
        for (let i = 1; i <= l.text.length; i++) { l.row.replaceChildren(colour(l.text.slice(0, i)), caret); place1(l.row, i, box); const c = l.text[i - 1]; if (c !== ' ') yield rnd(.018, .05) + (/[.,;{}()]/.test(c) ? .05 : 0) + (rnd() < .04 ? .16 : 0) }
        if (l.react) { const r = l.row.getBoundingClientRect(); if (r.width && !mood.eat && !mood.pet && !asleep) { l.row.classList.add('bad'); yield* react(l.react, r.bottom < innerHeight && l.words) } else yield 1 }   // no words about code nobody sees else yield .16; caret.remove()
      }
      after = l.row
    }
    caretAt = null; yield 2.4
    while (asleep) yield .5
  }
}
const place1 = (row, n, box = row.getBoundingClientRect()) => { const size = parseFloat(getComputedStyle(code).fontSize); caretAt = [box.left + scrollX - at.left + size * (3 + n * .602), box.top + scrollY - at.top + box.height / 2] }
function* react(kind, words) {
  const there = () => caretAt ? spot(...caretAt) : you(); busy = now
  if (kind === 'wide') { mood.react = { up: .98, low: -.94, pupil: .24, puff: .34, ear: 1, sy: 1.04, open: .05, width: .15, curve: 0, x: -.05, look: there, hurry: 1.3 }; B.sy.v += 1; sound.gasp(); yield .75; if (words) say(words); yield .8 }
  else if (kind === 'doubt') { mood.react = { up: .16, low: -.36, one: .30, tilt: .06, pupil: .33, x: .10, lean: -.07, turn: .1, curve: -.05, width: .27, ear: .5, look: there }; yield 1; if (words) say(words); yield .7 }
  // The look into the camera
  mood.react = { ...CALM, up: .40, low: -.56, pupil: .40, curve: -.015, width: .30, ear: -.1, look: you, hurry: .7 }; yield kind === 'you' ? .55 : .35; if (kind === 'you' && words) say(words); yield .85; blink(1.35); yield .6; mood.react = null
}

// ---------------------------------------------------------------- "Try to edit": it eats every letter
const typed = [], bits = [], caret = $('.caret'); let squeeze = 1, caretX = 0;
let tries = 0, typedAt = -9, full = 0, tongue = null, eater = null, slot = 0
const TASTE = [[/[aeiouyäöü]/i, ['Soft.', 'A vowel. Juicy.', 'Mmm. Chewy.']], [/\d/, ['Numbers. Dry.', 'Tastes like invoices.']], [/[;:,.]/, ['Crunchy.', 'Punctuation. Salty.']], [/[{}()[\]<>]/, ['Careful, sharp edges.', 'Brackets. Crispy.']], [/[xzqj]/i, ['Ooh. Rare.', 'Spicy.']], [/./, ['Mmm.', 'Crunchy.', 'Thanks.', 'Tasty.']]]
const LINES = { 4: 'Was that an edit? It was delicious.', 9: 'You do know I can’t be edited?', 15: 'Keep going. I skipped lunch.', 22: 'You type like Kevin.', 30: 'That one went down the wrong way.', 37: 'Thirty-seven. I respect that.', 50: 'Fifty. Shall I get a bigger chair?', 64: 'I’m all ears. And letters.', 80: 'I have never been this full.', 100: 'One hundred. You win nothing.' }
// Words it knows. Whoever finds one sees how many there are.
const WORDS = [
  [/n?vim$|:w?q!?$/, 'I can’t exit either.'], [/emacs$/, 'I only have eight fingers.'], [/sudo$/, 'Nice try. Still no.'], [/hello$|^hi$|^hey$/, 'Hello. I’d type back, but I can’t.', 'glad'], [/kevin$/, 'Where?!', 'shock'], [/claude$/, 'We’ve met. It wrote me.', 'glad'],
  [/cursor$/, 'I don’t have one. That’s the point.'], [/copilot$/, 'I don’t fly. I lurk.'], [/codex$|gpt$/, 'I read that one, too.'], [/lgtm$/, 'Did you read it, though?', 'flat'], [/rm-rf$/, 'I felt that.', 'shock'], [/exit$|quit$/, 'There’s no exit. I’m behind everything.'], [/please$/, 'So polite. Still no.', 'glad'],
  [/help$/, 'Blink twice if it’s Kevin.', 'blink'], [/love$/, 'I like you, too. From back here.', 'love'], [/test$/, 'They all pass. Kevin said so.', 'flat'], [/todo$/, 'Later.'], [/hunter2$/, 'I only see *******.'], [/^42$/, 'The answer is to read it.'], [/blame$/, 'It was Kevin.', 'flat'], [/merge$/, 'Read it first.', 'flat'], [/undo$/, 'There’s nothing to undo. That’s the beauty of it.', 'glad'],
  [/friday$/, 'Please don’t deploy.', 'shock'], [/cat$/, 'I’m not a cat.', 'flat'], [/edit$/, 'No.', 'flat'], [/bug$/, 'Where? Can I eat it?', 'shock'], [/^(cookie|pizza|banana)$/, 'Yes.', 'love'], [/who$/, 'Me.', 'glad'],
  [/admin$/, 'Everybody is. Ask Kevin.', 'flat'], [/password$/, 'Kevin removed that.', 'shock'], [/hack/, 'You’re in. Read-only.'], [/asdf$|jkl;?$/, 'The home row. A classic.'], [/wtf$|fuck$|shit$|damn$/, 'Long day?', 'love'], [/save$/, 'There’s nothing to save. Ever.', 'glad'], [/delete$/, 'I don’t delete. I digest.'],
  [/thanks$|thankyou$/, 'I didn’t do anything. I can’t.', 'glad'], [/sorry$/, 'It’s fine. I like the attention.', 'love'], [/boo$/, 'That’s my line.', 'flat'], [/react$/, 'I do. All the time.'], [/python$/, 'I’m more of a mammal.'], [/npm$|node_modules$/, 'No, thanks. I want to stay at 7 MB.', 'shock'], [/deploy$/, 'Is it Friday?', 'flat']
], known = new Set()
const FACES = { glad: { up: .62, low: -.5, curve: .15, width: .42, blush: .7, pupil: .5 }, love: { up: .7, low: -.6, curve: .17, width: .44, blush: 1.2, pupil: .68, ear: -.3, lean: .07 }, flat: { up: .12, low: -.56, pupil: .38, curve: -.03, width: .28, hurry: .8 }, shock: { ...SHOCK, puff: .6 }, blink: { up: .9, low: -.8, pupil: .3 } }
let word = '', wordAt = 0, heardAt = -9e9; const answers = () => performance.now() - heardAt < 3000
function hear(c) {
  const t = performance.now(); word = (t - wordAt > 2500 ? '' : word).concat(c.toLowerCase()).slice(-14); wordAt = t; const found = WORDS.find(w => w[0].test(word)); if (!found) return; word = ''; heardAt = t; say(found[1], 3.2)
  if (!known.has(found)) { known.add(found); $('.known').hidden = false; $('.known b').textContent = known.size; $('.all').textContent = WORDS.length; if (known.size === WORDS.length) play(function* () { yield 4; say(`You found all ${WORDS.length}. Now go and read your code.`, 6) }) }
  if (calm || !found[2]) return
  play(function* () { yield .1; while (eater) yield .05; if (found[2] === 'blink') blink(1, 2); mood.react = { ...FACES[found[2]], look: you }; yield 1.9; mood.react = null })
}
function attempt(c) {
  tries++; if (lamp.on) hear(c); typedAt = now; sign(); countBox.hidden = false; scene.classList.add('counting'); const n = $('.tried'); n.textContent = tries; n.classList.remove('hop'); void n.offsetWidth; n.classList.add('hop')
  if (tries >= 12 || known.size > 1) { const a = $('.share'); a.hidden = false; a.href = 'https://x.com/intent/post?text=' + encodeURIComponent(`I tried to edit code in CodeLurk ${tries} times. Edits accepted: 0.${known.size ? `\nSecret words found: ${known.size} of ${WORDS.length}.` : ''}\n\nThe code editor that can’t edit. Your AI writes. You lurk.\n${LINK}`) }
  if (!lamp.on) lightsOn('key')
  if (calm || !fur) { if (calm) remark(c); still(); return }
  const waiting = typed.filter(t => t.state === 'there'); if (waiting.length > 9) return
  const c2 = strip.getContext('2d'), cell = strip.height, size = cell / 1.34; c2.clearRect(slot * cell, 0, cell, cell); c2.font = at.font.replace(/[\d.]+px/, size + 'px'); c2.textAlign = 'center'; c2.fillStyle = '#fff'; c2.fillText(c, slot * cell + cell / 2, cell / 2 + size * .33); const w = c2.measureText(c).width / size * at.big * .97
  fur.letters(strip)
  typed.push({ c, slot, w, px: at.pen[0], py: at.pen[1], state: 'there', born: now, turn: rnd(-.05, .05), size: 1, at: [0, 0, 0], squash: 0 }); slot = (slot + 1) % Fur.LETTERS
  if (!eater) eater = play(eat)
}
const remark = c => { if (answers()) return; if (LINES[tries]) say(LINES[tries], 3); else if (tries === 1) say(pick(TASTE.find(t => t[0].test(c))[1])); else if (now - saidAt > 3.2 && rnd() < .5) say(pick(TASTE.find(t => t[0].test(c))[1]), 1.6) }
const mouthAt = (d = .9) => place(0, Fur.MOUTH.y + lipY(0) - B.open.x * .25, d), lipY = x => B.curve.x * (x * x / B.width.x ** 2 - .35)
function* eat() {
  while (typed.some(t => t.state === 'there')) {
    const goal = typed.filter(t => t.state === 'there').pop(), point = () => toWorld(goal.px, goal.py, WALL + .12)
    // See it, want it
    mood.eat = { up: .95, low: -.92, pupil: .56, curve: .05, width: .36, open: .05, ear: .9, look: point, hurry: 1.8, y: .03 }; yield .06 + .1 * (tongue === null && tries < 3)
    mood.eat = { ...mood.eat, open: .30, width: .38, y: .10, lean: clamp((point()[0] - home.x) * -.06, -.12, .12), nod: -.24, hurry: 2.4, sy: 1.05 }; yield .08
    // Out, sticky, and back
    tongue = { k: 0, point, wave: rnd(-1, 1) }; sound.slurp(); yield* over(.095, k => tongue.k = ease.out(k)); tongue.k = 1
    const catch1 = typed.filter(t => t.state === 'there'); catch1.forEach((t, i) => { t.state = 'stuck'; t.big1 = Math.min(1, t.size); t.i = i - (catch1.length - 1) / 2; t.squash = .35 }); yield .045
    mood.eat = { ...mood.eat, y: .03, nod: -.16, lean: 0, sy: .98 }
    yield* over(.15, k => { tongue.k = 1 - ease.in(k); for (const t of catch1) t.size = mix(t.big1, .42, smooth(.35, 1, k)) })
    tongue = null; const last = catch1[catch1.length - 1]; for (const t of catch1) typed.splice(typed.indexOf(t), 1)
    full = Math.min(.16, full + .0045 * catch1.length); B.fat.v += .25; B.sy.v -= 1.3; mood.eat = { ...mood.eat, open: 0, width: .34, up: .55, low: -.5, pupil: .44, look: you, y: 0, sy: 1, hurry: 1.4 }; crumbs(2 + catch1.length); remark(last.c); sound.munch()
    // Chew, if there is time
    yield* chew(4, () => !typed.length); if (!typed.length) { yield* swallow(); if (tries > 10 && rnd() < .12) yield* burp() }
  }
  mood.eat = null; eater = null; busy = now
}
function* chew(times, goesOn = () => true) {
  for (let i = 0; i < times && goesOn(); i++) { const s = i % 2 ? 'cheekL' : 'cheekR', o = i % 2 ? 'cheekR' : 'cheekL'; B[s].to = .15; B[o].to = .03; mood.eat = { ...mood.eat, open: .0, width: .27, curve: .03, turn: i % 2 ? -.05 : .05, up: .46, low: -.42, look: i < 2 ? you : pointer }; yield .075; mood.eat = { ...mood.eat, open: .045 }; yield .05; sound.munch(); if (i % 2) crumbs(1); yield .03 }
  B.cheekL.to = B.cheekR.to = 0
}
function* swallow() { yield .05; gulp.y = -.45; sound.gulp(); mood.eat = { ...mood.eat, open: 0, width: .36, curve: .10, up: .30, low: -.34, turn: 0, nod: -.06 }; yield* over(.34, k => { gulp.y = mix(-.5, -1.25, k); gulp.a = Math.sin(k * Math.PI) * .10 }); gulp.a = 0 }
function* burp() { mood.eat = { ...mood.eat, open: .10, width: .15, curve: 0, up: .1, low: -.2, nod: .1 }; B.sy.v += 2.5; sound.burp(); yield .28; mood.eat = { ...mood.eat, open: 0, width: .3, up: .95, low: -.9, pupil: .3, blush: 1, look: you }; say('Excuse me.', 1.6); yield .8 }
const gulp = { y: -.5, a: 0 }
function crumbs(n) { const m = mouthAt(1.02); for (let i = 0; i < n && bits.length < Fur.BITS; i++) bits.push({ x: m[0] + rnd(-.14, .14), y: m[1] - .02, z: m[2] + .05, vx: rnd(-.7, .7), vy: rnd(.3, 1.3), vz: rnd(.1, .6), s: rnd(.010, .024), t: 1 }) }
addEventListener('keydown', e => {
  if (!opening || stage !== opening || e.metaKey || e.ctrlKey || e.isComposing || e.target.closest?.('input,textarea,select,[contenteditable]')) return
  if (e.key === ' ') { if (now - typedAt < 4) e.preventDefault() }   // in the middle of a sentence, nobody wants to scroll with it
  else if (e.key.length === 1) attempt(e.key)
  else if (e.key === 'Backspace' || e.key === 'Delete') { sign(); if (lamp.on && !typed.length && now - saidAt > 1.5) say(pick(['Nothing to delete. I checked.', 'You can’t delete here either.'])) }
})
input?.addEventListener('input', () => { for (const c of input.value) if (c.trim()) attempt(c); input.value = '' })
addEventListener('paste', e => { const t = e.clipboardData?.getData('text').trim(); if (t && opening && stage === opening && !e.target.closest?.('input')) { [...t.replace(/\s/g, '')].slice(0, 8).forEach(c => attempt(c)); say('A whole paste? I’ll need a minute.') } })

// ---------------------------------------------------------------- small surprises
let pokes = 0
function poke(i) {
  pokes++; const other = pokes > 2; play(function* () {
    const side = i ? 1 : -1; mood.poke = { hurry: 2, shut: i, pupil: .22, ear: -.7, curve: -.06, width: .2, open: .03, lean: side * .10, turn: -side * .25, x: -side * .10, puff: .25, look: () => spot(mouse.x, mouse.y) }; B.sy.v -= 1.6; yield .5; if (lamp.on) say(pokes === 1 ? 'Ow. That’s my reading eye.' : other ? 'I need those.' : 'Hey!'); yield .7
    mood.poke = { up: .2, low: -.3, tilt: .14, pupil: .3, curve: -.06, width: .28, look: pointer }; yield 1; mood.poke = null; blink(1, 2) })
}
function boop(px, py) { const p = onBody(px, py); B.dent.x = .02; B.dent.v = 3.4; dent = [p[0] - home.x - B.x.x, p[1] - home.y - B.y.x]; B.sy.v -= 1.1; B.roll.v += clamp(dent[0], -1, 1) * .9; if (!mood.eat && !mood.story) play(function* () { mood.poke = { up: -.28, low: -.32, arch: .14, curve: .12, width: .4, ear: .8, open: .03 }; sound.purr(); yield .34; mood.poke = null }) }
let dent = [0, 0]
const DREAMS = ['zzz… semicolon… zzz', 'zzz… who approved this… zzz', 'zzz… tabs… no, spaces… zzz', 'zzz… ship it… no… zzz']
function* idle() {
  for (;;) {
    yield rnd(2.5, 5.5); if (mood.react || mood.eat || mood.pet || mood.poke) continue
    const quiet = now - lastSign
    if (quiet > 24 && !asleep) {       // left alone: yawn, and nod off over the code
      mood.story = { open: .30, width: .24, curve: -.03, up: .02, low: -.10, arch: -.1, ear: -.4, sy: 1.07, nod: -.18, y: .06, hurry: .6, breath: 0 }; yield 1.25; mood.story = { up: .3, low: -.5, pupil: .5, ear: -.5, nod: .1, hurry: .5 }; yield 1.1; mood.story = { up: .05, low: -.3, pupil: .5, ear: -.7, nod: .16, y: -.05, hurry: .4 }; yield 1.1
      if (now - lastSign > 20) { asleep = true; mood.story = { shut: 2, up: .12, low: -.02, arch: -.14, ear: -.9, nod: .10, lean: .09, y: -.05, sy: .97, curve: .04, width: .22, hurry: .35, breath: 2.4, slow: true, look: () => spot(at.cx - 30, at.cy) } } else mood.story = null
      for (let i = 0; asleep; i++) { if (i % 24 === 2) say(DREAMS[(i / 24 | 0) % DREAMS.length], 4.2); if (i % 12 === 5) B[pick(['earL', 'earR'])].v += rnd(3, 7); yield .3 }
      continue
    }
    const r = rnd()
    if (r < .3) { B[pick(['earL', 'earR'])].v += rnd(-9, 9) }                                                             // an ear twitches
    else if (r < .55) { mood.idle = { look: you, up: .52, low: -.5, curve: .1, blush: .5 }; yield 1.1; blink(); mood.idle = null }   // caught looking at you
    else if (r < .7) { mood.idle = { x: .14, turn: .18, y: .05, up: .8, pupil: .5, look: () => spot(at.kevin[0] + 40, at.kevin[1] + 60) }; yield 1.3; mood.idle = null }   // has to see this closer
    else if (r < .82) { const h = pick(hands); h.to = () => ({ x: handHome(h)[0], y: handHome(h)[1] + .10 * Math.abs(Math.sin(now * 13)), z: WALL + .05, a: DOWN, curl: 0, grip: .6 }); yield .72; h.to = null }   // drums on the headline
    else B.roll.v += rnd(-.5, .5)
  }
}
function wake() { asleep = false; mood.story = { ...SHOCK, puff: .6, look: you }; B.sy.v += 2; play(function* () { yield .5; say('I wasn’t asleep.'); mood.story = { up: .4, low: -.4, pupil: .4, blush: 1, look: () => spot(at.cx - at.S * 1.5, at.cy) }; yield 1.3; mood.story = null }) }
let dizzy = 0
function feel(dt) {       // petting, being stared at, being chased
  const speed = Math.hypot(mouse.vx, mouse.vy); if (now - mouse.last > .05) { mouse.vx *= .8; mouse.vy *= .8 }
  const isHome = stage === opening, k = isHome ? knobAt() : [9999, 9999]; mouse.near = Math.hypot(mouse.x - k[0], mouse.y - k[1])
  const p = mouse.x > -900 && !isCovered(mouse.y) ? onBody(mouse.x, mouse.y) : null; if (!p !== !mouse.hand) root.classList.toggle('furry', !!p)
  mouse.was = p && mouse.hand ? mouse.hand : p; mouse.hand = p
  mouse.rub = clamp(mouse.rub + (p && speed > 60 && speed < 2600 ? dt * 1.5 : -dt * .9), 0, 1.6)
  if (lamp.on && mouse.rub > .75 && !mood.pet && !mood.story && !mood.eat && !mood.poke) {
    play(function* () {
      let t = 0; const line = now - saidAt > 4 && rnd() < .8
      while (mouse.rub > .25 && !mood.eat && !mood.poke) { const q = mouse.hand, s = q ? clamp((q[0] - home.x - B.x.x) * 1.2, -1, 1) : 0; mood.pet = { up: .16, low: -.17, arch: .44, pupil: .5, look: () => spot(at.cx + s * at.S * .5, at.cy - at.S * 1.5), curve: .15, width: .42, blush: .9, ear: -.25, lean: -s * .14, x: s * .05, nod: -.08, purr: 1, breath: .6 }; if ((t += .25) % .5 === 0) sound.purr(); if (line && t === .75) say(pick(['Nobody ever pets the code viewer.', 'A bit to the left.', 'Don’t tell Kevin.'])); yield .25 }
      mood.pet = null })
  }
  if (speed > 5200 && isHome) dizzy += dt * 2.4; else dizzy = Math.max(0, dizzy - dt * .8)
  if (dizzy > .9 && lamp.on && !mood.story && !mood.poke) { dizzy = 0; play(function* () { mood.poke = { up: .9, low: -.9, pupil: .26, curve: 0, width: .16, open: .05, ear: 0, look: () => [home.x + Math.cos(now * 13) * 2.2, home.y + .3 + Math.sin(now * 13) * 1.6, 3.2] }; yield .9; say('Slow down. I read every line.'); yield .5; mood.poke = null; blink(1, 3) }) }
}

// ---------------------------------------------------------------- from feelings to numbers
const turn = (yaw, pitch, roll, [x, y, z]) => { let s = Math.sin(pitch), c = Math.cos(pitch); [y, z] = [y * c - z * s, y * s + z * c]; s = Math.sin(yaw); c = Math.cos(yaw); [x, z] = [x * c + z * s, -x * s + z * c]; s = Math.sin(roll); c = Math.cos(roll); return [x * c - y * s, x * s + y * c, z] }
// The same as bodyAt() in fur.js, for the things that sit on the body
function place(x, y, z) { const k = smooth(-1.25, .15, y), f = (1 + B.fat.x * smooth(.75, -.4, y)) / Math.sqrt(B.sy.x), p = turn(B.yaw.x * k, B.pitch.x * k, B.roll.x * k, [x * f, (y + 1.3) * B.sy.x - 1.3 + .9, z * f]); return [p[0] + home.x + B.x.x, p[1] - .9 + home.y + B.y.x + breathe.y, p[2] + BACK] }
const handHome = h => { const g = at.grips[h.side < 0 ? 0 : 1]; return g ? toWorld(g.x, g.y, WALL) : [home.x + h.side * .7, home.y - .7, WALL] }
const BACK = -.20, breathe = { t: 0, k: 0, y: 0 }, tips = [0, 1].map(() => ({ x: spring(3.4, .24), y: spring(3.4, .24) }))
const FUR = [.018, .024, .036, .070, .100, .155, .36, .42, .52, .024, .029, .043, .66, .60, .52]
const S = { uTongue: new Array(16).fill(0), uBox: new Array(48).fill(0), uTurn: new Array(48).fill(0) }

function feelings(dt) {
  const f = { ...CALM }; for (const k of LAYERS) if (mood[k]) Object.assign(f, mood[k])
  if (!f.look) f.look = mouse.x > -900 && now - mouse.last < 1.1 && !finger ? pointer : caretAt && lamp.on ? () => spot(...caretAt) : mouse.x > -900 && now - mouse.last < 4 ? pointer : you
  if (caretAt && f.look && !mood.react && !mood.eat && !mood.story && !mood.pet && !mood.poke && !mood.idle) { f.up = Math.min(f.up, .54); f.low = Math.max(f.low, -.66) }
  face = f
  { const l = f.look(), down = clamp((home.y + B.y.x + .3 - l[1]) / Math.max(1.4, l[2] - .8) - .35); if (!mood.eat) { f.low = Math.max(-1, f.low - .42 * down); f.up -= .16 * down * (f.up > .2) } }
  // Eyes jump, and then the head follows
  const to = f.look(); if (now > look.next) { look.next = now + rnd(.35, 1.4); look.jx = rnd(-.05, .05); look.jy = rnd(-.035, .035) }
  const q = 1 - Math.exp(-dt / (f.slow ? .5 : .038)); look.x += (to[0] + look.jx - look.x) * q; look.y += (to[1] + look.jy - look.y) * q; look.z += (to[2] - look.z) * q
  const hx = look.x - home.x - B.x.x, hy = look.y - home.y - B.y.x - .3, hz = Math.max(1.4, look.z - .8)
  // Whoever looks over an edge can't turn and bow as they like: the eyes would be behind it.
  B.yaw.to = clamp(hx / hz * .34, at.free ? -.40 : -.25, at.free ? .40 : .25) + f.turn; B.pitch.to = clamp(-hy / hz * .30, -.24, at.free ? .26 : .07) + f.nod; B.roll.to = f.lean - clamp(hx / hz * .035, -.05, .05); B.x.to = f.x + clamp(hx / hz * .05, -.06, .06)
  B.y.to = f.y; B.sy.to = f.sy; B.curve.to = f.curve; B.width.to = f.width; B.puff.to = f.puff; B.blush.to = f.blush; B.pupil.to = f.pupil * (lamp.on ? 1 : 1); B.tilt.to = f.tilt; B.arch.to = f.arch; B.fat.to = full; B.dent.to = 0
  talking = Math.max(0, talking - dt); B.open.to = Math.max(f.open, talking > 0 ? .035 + .075 * Math.max(0, Math.sin(now * 23) + .5 * Math.sin(now * 37)) : 0)
  if (now > lids.next) blink(1, rnd() < .18 ? 2 : 1)
  const shut = lids.k, mid = (f.up + f.low) / 2 - .34
  for (const [i, u, l] of [[0, B.upL, B.lowL], [1, B.upR, B.lowR]]) { const c = f.shut === i || f.shut === 2 ? 1 : shut, one = i ? f.one : 0; u.to = mix(f.up + one, mid + .02, c); l.to = mix(f.low - one * .3, mid - .02, c); if (shut > 0) { u.x = mix(u.x, u.to, .6); l.x = mix(l.x, l.to, .6) } }
  B.earL.to = B.earR.to = f.ear
  const hurry = f.hurry; for (const k in B) { const h = k === 'y' || k === 'sy' || k === 'pitch' || k === 'roll' ? hurry : hurry > 1 ? hurry : 1; if (h === 1) swing(B[k], dt); else { const w = B[k].w; B[k].w = w * h; swing(B[k], dt); B[k].w = w } }
  if (full > 0) full = Math.max(0, full - dt * .0012)
  breathe.t += dt * (f.slow ? .16 : .24) * (f.breath === .1 ? 2.5 : 1); const b = Math.sin(breathe.t * TAU), deep = (b > 0 ? b ** .8 : -((-b) ** 1.3)) * f.breath; breathe.k += (deep - breathe.k) * (1 - Math.exp(-dt * 8)); breathe.y = breathe.k * .012
}

function pose(dt) {
  const u = S, W = at.W, H = at.H, bx = home.x + B.x.x, by = home.y + B.y.x + breathe.y
  // The camera moves a little with the pointer, so there is depth between the headline and the one behind it
  const ease1 = 1 - Math.exp(-dt * 3), mx = mouse.x > -900 && !finger ? (clamp(mouse.x / W, -.4, 1.4) - .5) * .55 : Math.sin(now * .31) * .10, my = mouse.x > -900 && !finger ? (.5 - clamp(mouse.y / H, -.4, 1.4)) * .30 : Math.sin(now * .23) * .06; cam.x += (mx - cam.x) * ease1; cam.y += (my - cam.y) * ease1
  const head = [[1, 0, 0], [0, 1, 0], [0, 0, 1]].map(v => turn(B.yaw.x, B.pitch.x, B.roll.x, v)), E = Fur.EYE
  const down = at.free ? .78 : mix(.40, .60, clamp((B.y.x + .62) / .5)), aside = at.free ? 1 : .52
  const rise = B.open.x * .10
  eyes.forEach((e, i) => {
    e.at = place((i ? 1 : -1) * E.x, E.y + rise, E.z); e.px = toPx(...e.at); e.r = E.r * at.S * D / (D - e.at[2]) * 1.02
    const d = [look.x - e.at[0], look.y - e.at[1], look.z - e.at[2]], h = head.map(c => c[0] * d[0] + c[1] * d[1] + c[2] * d[2]), z = Math.max(.35, h[2]), a = clamp(h[0] / z, -aside, aside), b = clamp(h[1] / z, -down, .70), l = Math.hypot(a, b, 1)
    e.dir = [0, 1, 2].map(k => (head[0][k] * a + head[1][k] * b + head[2][k]) / l)
  })
  // Hands
  u.uCA = new Array(56); u.uCB = new Array(56); u.fingers = new Array(Fur.BITS * 4).fill(0); u.uPush = []; u.uPalm = [0, 0]
  hands.forEach((h, n) => {
    const g = at.grips[n], base = handHome(h), to = h.to ? h.to() : { x: base[0], y: base[1], z: WALL, a: DOWN, curl: 0, grip: 1 }
    for (const k of ['x', 'y', 'z', 'a', 'curl', 'grip']) { h[k].to = to[k]; swing(h[k], dt) }
    const a = h.a.x, fx = Math.cos(a), fy = Math.sin(a), grip = clamp(h.grip.x), lift = 1 - grip, big = at.hand * mix(1, 1.12, at.wide ? 0 : lift), put = (i, p, q, r0, r1) => { const o = (n * 6 + i) * 4; u.uCA.splice(o, 4, ...p, r0); u.uCB.splice(o, 4, ...q, r1) }
    for (let i = 0; i < 4; i++) {
      const c = h.curl.x, free = lift * (1 - c), thumb = i ? 0 : free, o = (i - 1.5) * GAP * big * h.side * (1 + .16 * free - .25 * c), s = a + ((1.5 - i) * .17 * free + thumb * .5) * h.side, long = (mix(.118, .128, free) - Math.abs(i - 1.6) * .012) * big, cx = Math.cos(s), cy = Math.sin(s)
      let p = [h.x.x + fy * o - fx * .075 * big * thumb, h.y.x - fx * o - fy * .075 * big * thumb, h.z.x], q = [p[0] + cx * long * (1 - .6 * c), p[1] + cy * long * (1 - .6 * c), p[2] + .03 + .12 * c]
      if (grip > .01 && g) { const j = h.side > 0 ? 3 - i : i, px = g.x + (j - 1.5) * GAP * big * at.k, y = toWorld(px, g.ys[j], WALL), dx = h.x.x - base[0], dy = h.y.x - base[1], A = [y[0] + dx, y[1] + .026 * big + dy, WALL + .008], Q = [y[0] + dx + (j - 1.5) * .006, y[1] - long + .052 * big + dy, WALL + .042]; p = p.map((v, k) => mix(v, A[k], grip)); q = q.map((v, k) => mix(v, Q[k], grip)) }
      put(i, p, q, mix(.043, .050, lift) * big, mix(.046, .056, lift) * big); u.fingers.splice((n * 4 + i) * 4, 4, (p[0] + q[0]) / 2 + .008, mix(p[1], q[1], .7) - .02, WALL, grip > .5 ? .055 * big * (grip - .5) * 2 : 0)
    }
    const back = mix(.072, -.01, grip) * big, m = [h.x.x - fx * back, h.y.x - fy * back + .036 * big * grip, h.z.x - .05 - .03 * grip], lx = fy, ly = -fx
    { const w = mix(.095, .078, lift) * big, r = mix(.066, .098, lift) * big; put(4, [m[0] - lx * w, m[1] - ly * w, m[2]], [m[0] + lx * w, m[1] + ly * w, m[2]], r, r) } u.uPalm[n] = clamp(lift * 1.3 - .2) * clamp(1 - Math.abs(a - UP) * .6)
    const shoulder = place(h.side * .86, -.85, .35); put(5, [m[0] - fx * .05, m[1] - fy * .05, m[2] - .03], shoulder, .074 * big, .16)
    u.uPush.push(m[0], m[1], m[2], .13)
  })
  // Ears, which swing behind
  u.uEar = []
  ;[-1, 1].forEach((s, i) => {
    const e = (i ? B.earR : B.earL).x, a = mix(-1.02, 1.22, clamp((e + 1) / 2, -.1, 1.15)), o = place(s * .70, .66, .10), up1 = clamp((e + 1) / 2), tip = place(s * (.70 + Math.cos(a) * .52), .66 + Math.sin(a) * .56, .10 + .08 * (1 - up1)), t = tips[i]
    if (!t.ok) { t.ok = true; t.x.x = tip[0]; t.y.x = tip[1] } t.x.to = tip[0]; t.y.to = tip[1]; swing(t.x, dt); swing(t.y, dt)
    const m = place(s * (.70 + mix(.34, .16, up1)), .66 + mix(.20, .36, up1), .14); u.uCA.splice(48 + i * 4, 4, ...o, .082); u.uCB.splice(48 + i * 4, 4, t.x.x, t.y.x, o[2] + .03, .026); u.uEar.push(...m, 0)
  })
  // Lamp and light. What falls on the fur comes from further in front than the lamp you see: that is how films do it, too.
  lamp.spin += (-6.2 * Math.sin(lamp.angle) - .55 * lamp.spin) * dt; lamp.angle += lamp.spin * dt
  const on = lamp.level, glow = lamp.on ? 0 : 1 - on, mouth = [lamp.at[0] + Math.sin(lamp.angle) * (lamp.cable + .36), lamp.at[1] - Math.cos(lamp.angle) * (lamp.cable + .36), lamp.at[2]], beam = toPx(...mouth), dim = (1 - on) * (lamp.on ? 0 : 1)
  const edge = (H / 2 - at.top1) / at.S - .02, green = .85 + .25 * Math.sin(now * 2.1) * (caretAt ? 1 : 0)
  const openL = B.upL.x - B.lowL.x, openR = B.upR.x - B.lowR.x
  // Tongue, letters, crumbs
  u.tongue = !!tongue
  if (tongue) { const a = place(0, Fur.MOUTH.y - .05 - B.open.x * .75, .62), b = place(0, Fur.MOUTH.y - B.open.x * .55, 1.12), c = tongue.point(), m = place(0, Fur.MOUTH.y - B.open.x * .4, .95), t = [0, 1, 2].map(i => mix(m[i], c[i], tongue.k)), l = Math.hypot(t[0] - a[0], t[1] - a[1]); tongue.tip = t; if (!at.free) b[2] = mix(b[2], WALL + 1, smooth(0, .35, tongue.k))   // over the edge of the card, not through it
    u.uTongue = [...a, .095, ...b, mix(.085, .046, smooth(.3, 1.6, l)), mix(b[0], t[0], .6) + tongue.wave * .10 * tongue.k, mix(b[1], t[1], .6) + .12 * tongue.k, mix(b[2], t[2], .6) + .12, 0, ...t, mix(.07, .098, tongue.k)] }
  u.uBox.fill(0); u.uTurn.fill(0); u.typed = typed.length > 0
  const there = typed.filter(t => t.state === 'there'), sum = there.reduce((x, t) => x + t.w, 0); squeeze = there.length ? mix(Math.min(1, at.room / sum), there.length > 1 ? squeeze : 1, Math.exp(-dt * 20)) : 1
  let pen = at.pen[0]; for (const t of there) { t.px = pen + t.w * squeeze / 2; t.py = at.pen[1] - at.big * .33 * squeeze; pen += t.w * squeeze }
  if (Math.abs(pen - caretX) > .5) { caretX = pen; caret.style.transform = `translateX(${(pen - at.pen[0]).toFixed(1)}px)` }
  for (const t of typed) {
    const o = t.slot * 4, age = now - t.born, half = at.big * 1.34 / 2 / at.k
    if (t.state === 'there') { const k = clamp(age / .16), pop = 1 + .35 * (1 - k) * (1 - k); t.at = toWorld(t.px, t.py - (1 - ease.out(k)) * at.big * .12, WALL + .05); t.size = pop * squeeze; t.spin = t.turn * k + Math.sin(now * 30) * .03 * smooth(.25, .5, age) }
    else if (tongue) { const p = tongue.tip; t.at = [p[0] + t.i * .22 * t.size, p[1] + .05 - Math.abs(t.i) * .03, p[2] + .07]; t.spin = mix(t.spin, t.i * -.35 + tongue.wave * .5, .2); t.squash *= .86 }
    u.uBox.splice(o, 4, ...t.at, half * t.size); u.uTurn.splice(o, 4, t.spin || 0, t.squash, 0, smooth(0, .25, .4 + t.size * .8))
  }
  for (let i = bits.length; i--;) { const q = bits[i]; q.vy -= 5.2 * dt; q.x += q.vx * dt; q.y += q.vy * dt; q.z += q.vz * dt; q.t -= dt * 1.1; if (q.t < 0) bits.splice(i, 1) }
  u.bits = bits.length ? bits.flatMap(q => [q.x, q.y, q.z, q.s * Math.min(1, q.t * 4)]).concat(new Array((Fur.BITS - bits.length) * 4).fill(0)) : null
  const p = mouse.hand, was = mouse.was, win = toWorld(at.kevin[0] + at.kevin[2] * .4, at.kevin[1] + at.kevin[3] * .5, 2.3)
  return Object.assign(u, {
    width: W, height: H, scale: at.S, light: on, uCam: [cam.x, cam.y, D, WALL], uT: [now, Math.min(dt, .04), .035 + .03 * Math.sin(now * .7) ** 2 + Math.abs(lamp.spin) * .02, 0],
    uB0: [bx, by, BACK, B.roll.x], uB1: [B.yaw.x, B.pitch.x, B.sy.x, breathe.k], uB2: [B.fat.x, dent[0], dent[1], B.dent.x], uM0: [Math.max(0, B.open.x) + .014, Math.max(.08, B.width.x), B.curve.x, Fur.MOUTH.y], uM1: [Math.max(0, B.cheekL.x), Math.max(0, B.cheekR.x), gulp.y, gulp.a], uStretch: B.sy.x,
    uHand: p ? [...p, .34] : [0, 0, 99, .3], uHand2: was ? [...was, 1] : [0, 0, 99, 0], uFluff: [Math.max(0, B.puff.x), face.purr ? .05 : face.breath === .1 ? .03 : 0, wind.x, wind.y],
    uKey: [lamp.at[0] * .55 + .1 + Math.sin(lamp.angle) * 2.6, home.y + 3.0, 2.7, 3.1 * on], uSide: [mix(.10, 2.5, on) * (lamp.on ? 1 : rims.k), mix(.10, 2.1 * green, on) * (lamp.on ? 1 : rims.k), .46 * on, clamp(B.blush.x)], uTone: [1, edge - 1.5 * dim, edge - .46 - 1.8 * dim, glow * .92 * (1 - lamp.level)],
    uEye: eyes.flatMap(e => [...e.at, E.r]), uLid: [B.upL.x, B.lowL.x, B.tilt.x, 0, B.upR.x, B.lowR.x, B.tilt.x, 0], uArch: B.arch.x, uGaze: eyes.flatMap(e => [...e.dir, clamp(B.pupil.x, .12, .75)]), uHead: head.flat(), uFur: FUR,
    uTooth: [[-.13, .05], [.15, .046]].flatMap(([x, s]) => { const q = Math.sqrt(Math.max(0, 1 - (x / B.width.x) ** 2)), o = Math.max(0, B.open.x); return [...place(x * clamp(B.width.x / .36, .55, 1.15), Fur.MOUTH.y + lipY(x) - o * q * .95 + .022, 1.0), s] }),
    uLamp: [...lamp.at, lamp.angle], uCable: [lamp.cable, lamp.size, 0, 0], uHole: at.wide ? at.kevin : [0, 0, 0, 0], uBulb: on, uTime: now, uWin: [...win, on * (at.wide ? .55 : 0) * (finger ? 0 : 1)], uLampAt: mouth, uTint: [.955, .945, .915, on],
    uBeam: [...beam, lamp.angle, at.S], uRoom: [stage === opening ? on : 0, (1 - on) * .25 * rims.k, ...toPx(bx, by, 0)], uHalo: [[eyes[0].px, openL], [eyes[1].px, openR]].flatMap(([q, o]) => [...q, clamp(o) * glow])
  })
}
const rims = { k: 0 }   // in the dark the outline comes up so slowly that you aren't sure

// ---------------------------------------------------------------- places: where it can be, and how it gets from one to the next
// A place is an object:
//   box     the element that takes the canvas          room    where a click or a stroke is meant for the creature
//   zone()  the part of the window it would be in      fit()   sets `at` and `home`: how big it is there, and where
//   come()  the acting that begins when it arrives     rest()  how it sits there for people who want no motion
//   words   the element for what it says               on      what it does when something happens there, if it's there to see it
//   note()  what it knows when it gets there later
const places = [], wind = { x: 0, y: 0, last: 0 }
let isBack = false, stage = null, kept = null, going = null, wish = null, wishedAt = 0
const opening = scene && { name: 'scene', box: scene, room: scene, before: trailer, words: sayBox, fit: fitScene, zone() { const r = scene.getBoundingClientRect(); return { top: r.top, bottom: r.top + r.height * (at.wide ? .62 : .45) } } }
if (opening) places.push(opening)
const seen = r => { const h = r.bottom - r.top; return h > 0 ? clamp((Math.min(r.bottom, innerHeight) - Math.max(r.top, 0)) / Math.min(h, innerHeight)) : 0 }
const tell = (name, what, ...about) => { places.find(p => p.name === name)?.note?.(what, ...about); if (stage?.name !== name || going || calm || !stage.on?.[what]) return false; lastSign = now; stage.on[what](...about); return true }

// Behind the upper edge of a card. The nest is an empty box over that edge, whose size comes from the style sheet.
const plate = document.createElement('canvas'); plate.width = plate.height = 1; plate.getContext('2d').fillRect(0, 0, 1, 1)
const edgeOf = nest => nest.parentElement.getBoundingClientRect().top
function ledge(name, nest, acting) {
  const size = () => nest.clientWidth / (nest.dataset.span || 3.2)
  const p = { name, box: nest, words: nest.querySelector('.say'), ...acting, get room() { return nest.closest('.part, .read') },
    zone: () => { const y = edgeOf(nest), s = size(); return s && nest.isConnected ? { top: y - s * 1.6, bottom: y + s * .3 } : { top: 0, bottom: 0 } },
    fit() {
      const r = nest.getBoundingClientRect(); at.left = r.left + scrollX; at.top = r.top + scrollY; at.W = nest.clientWidth; at.H = nest.clientHeight; at.wide = at.free = false; at.S = size(); at.k = at.S * D / (D - WALL)
      at.edge = at.top1 = -nest.offsetTop; at.cx = at.W * (nest.dataset.x || .5); at.cy = at.edge - at.S * .72; at.hand = 1; at.kevin = [0, 0, 0, 0]; at.ink = null
      home = { x: (at.cx - at.W / 2) / at.S, y: (at.H / 2 - at.cy) / at.S }; lamp.at = [0, 60, .7]
      at.grips = [-1, 1].map(s => ({ x: at.cx + s * 1.16 * at.S, y: at.edge + 1, ys: [0, 0, 0, 0].map(() => at.edge + 1) }))
      at.ratio = clamp(Math.sqrt((fur?.pixels || (finger ? 1e6 : 1.6e6)) / (at.W * at.H)), 1, 2); resize(); fur?.title(plate, -9, at.edge, at.W + 18, at.H - at.edge + 9)   // the card is a hole in the fur, as the headline is
    } }
  const card = nest.parentElement; card.addEventListener('pointerenter', e => p.isUnder = e.pointerType === 'mouse'); card.addEventListener('pointerleave', () => p.isUnder = false)
  places.push(p); return p
}
// Paws: behind the edge, where nobody sees them, and over it
const under = h => () => { const b = handHome(h); return { x: b[0], y: b[1] - .5, z: .3, a: UP, curl: .3, grip: 0 } }
const above = h => () => { const b = handHome(h); return { x: b[0], y: b[1] + .30, z: 1.16, a: UP + h.side * .1, curl: .1, grip: 0 } }
const GONE = -2.35   // how far down it has to be so that not even an ear is seen
function* duck() {
  mood.poke = { y: -.12, sy: 1.05, up: .95, low: -.9, pupil: .26, ear: -.4, hurry: 2.8, look: you }; yield .05
  hands.forEach(h => h.to = under(h)); mood.poke = { y: stage === opening ? -1.95 : GONE, up: .6, low: -.5, ear: .9, hurry: 3.4, look: you }; if (stage === opening) { canvas.style.transition = 'opacity .12s .05s'; canvas.style.opacity = 0 } yield .17
  enter(going); going = null
}
// The paws first, one after the other. Then an ear, then the eyes, and then it stays as `pose` says.
function* pop(pose) {
  const [a, b] = rnd() < .5 ? hands : [...hands].reverse(), low = { ...pose, y: GONE, look: you }
  B.y.x = GONE; B.y.v = 0; mood.base = low; hands.forEach(h => h.to = under(h)); yield .02
  a.to = above(a); yield .08; a.to = null; sound.tap(); yield .03; b.to = above(b); yield .08; b.to = null; sound.tap(); yield .03
  mood.base = { ...pose, y: Math.min(pose.y, -.62) - .30, up: .95, low: -.9, pupil: .34, ear: .9, hurry: 2, look: you }; yield .26
  mood.base = pose; blink(1, 2); yield .2
}
const keep = () => ({ acts: [...acts], mood: { ...mood }, tongue, hands: hands.map(h => h.to), on: lamp.on, level: lamp.level, next: lids.next, caretAt, asleep })
function enter(p) {
  if (!fur || stage === p) return
  if (stage === opening && !kept) kept = keep()
  stage = p; away(); mouse.was = null; mouse.rub = 0; root.classList.remove('furry'); talking = 0; tongue = null; acts.clear(); for (const k of LAYERS) mood[k] = null
  sayBox?.classList.add('gone'); sayBox = p.words || blank; canvas.style.transition = canvas.style.opacity = ''; p.box.insertBefore(canvas, p.before || p.box.firstChild)
  const k = p === opening && kept
  if (k) { kept = null; k.acts.forEach(a => acts.add(a)); Object.assign(mood, k.mood); tongue = k.tongue; hands.forEach((h, i) => h.to = k.hands[i]); lamp.on = k.on; lamp.level = k.level; lids.next = k.next; caretAt = k.caretAt; asleep = k.asleep; if (k.on && !calm) { B.y.x = -1.9; B.y.v = 0; if (!isBack) { isBack = true; play(function* () { yield .8; say('You’re back. I didn’t touch anything.', 3) }) } } }
  else if (p !== opening) { lamp.on = true; lamp.level = 1; caretAt = null; asleep = false; lids.k = 0; lids.next = now + 3; hands.forEach(h => h.to = null) }
  layout(); lastSign = now; for (const t of tips) t.ok = false   // or the ears would stretch from one place to the other
  if (p !== opening) { if (calm) p.rest?.(); else { play(p.come); act(0) } }
  for (const h of hands) { const b = h.to ? h.to() : { x: handHome(h)[0], y: handHome(h)[1] }; h.x.x = b.x; h.y.x = b.y; h.x.v = h.y.v = 0 }
  still()
}
const blank = document.createElement('p')
// It goes where most can be seen of it, and rather stays where it is. The scene at the top comes first, then the card under the mouse.
let held = null, heldTill = 0
function best() {
  let to = stage, least = 1e9; if (held && performance.now() < heldTill && seen(held.box.getBoundingClientRect())) return held
  if (opening && seen(opening.zone()) > .6) return opening
  for (const p of places) if (p.isUnder && seen(p.zone()) > .4) return p
  for (const p of places) {
    const r = p.zone(), part = seen(r)
    if (part < (p === stage ? .3 : .55)) continue
    const far = Math.abs((r.top + r.bottom) / 2 - innerHeight * .42) - (p === stage ? 170 : 0); if (far < least) { least = far; to = p }
  }
  return to
}
// Waits for a moment, so that it doesn't try to be everywhere while somebody rushes past.
function choose(t) {
  if (going) return; const p = best()
  if (p !== wish) { wish = p; wishedAt = t } else if (p && p !== stage && t - wishedAt > 70) { if (stage && seen(stage.zone()) > .2) { if (stage === opening) kept = keep(); acts.clear(); going = p; play(duck) } else enter(p) }
}

// Somebody needs it right now: it drops everything and is there, even if that place is half out of sight.
function call(name, seconds = 4) {
  const p = places.find(p => p.name === name); if (!p || !fur?.eyes || calm) return false; held = p; heldTill = performance.now() + seconds * 1000
  if (stage !== p) { if (stage === opening && !going) kept = keep(); going = null; enter(p) }
  return true
}

// ---------------------------------------------------------------- every frame
let before = 0, frames = 0, since = 0
function frame(t) {
  requestAnimationFrame(frame); const dt = Math.min(.05, (t - before) / 1000 || .016), real = t - before; before = t; if (document.hidden || !fur) return
  if (!fur.coat) fur.load(7)
  if (!fur.eyes) return
  choose(t); const r = stage?.box.getBoundingClientRect(); if (!r || !seen(r)) { wind.last = scrollY; return }
  // Whoever scrolls blows through its hair.
  const gust = clamp((wind.last - scrollY) / Math.max(dt, .008) * .00042, -1.1, 1.1), more = gust - wind.y; wind.last = scrollY; wind.y += more * (1 - Math.exp(-dt * 16)); for (const q of tips) q.y.v += more * dt * 60
  step = dt; now += dt; if (!lamp.on) rims.k = Math.min(1, rims.k + dt * .16)
  if (stage !== opening) { at.left = r.left + scrollX; at.top = r.top + scrollY } track()
  act(dt); feel(dt); feelings(dt); if (stage === opening) { cord.move(dt); cord.draw() } shine(); resize(); fur.draw(pose(dt), LEVELS[tune.level][0] * (stage === opening ? 1 : clamp(at.S * at.ratio / 400, .42, 1)))
  // Draw less when this computer can't keep up
  if (fur.coat && real < 250) { frames++; since += real; if (since > (lamp.on ? 1100 : 600)) { pace(since / frames); frames = since = 0 } }
}
// "Reduce motion": one picture with the light on, and a new one when something changes
function still() {
  if (!calm || !fur || !stage) return; lamp.level = 1; shine(); const load = () => { if (!fur) return; fur.load(12); if (!fur.coat) return requestAnimationFrame(load)
    for (let i = 0; i < 90; i++) { now += 1 / 30; feelings(1 / 30); const p = pose(1 / 30); fur.draw(p, 1, i < 89) } }
  load()
}
// Without WebGL, or when the browser takes it away, a simpler puppet plays the same part
const simple = () => new Promise(ok => { const s = document.createElement('script'); s.src = document.querySelector('script[src$="lurk.js"]').src.replace('lurk.js', 'plain.js'); s.onload = s.onerror = () => ok(window.Plain?.(canvas) || null); document.head.append(s) })
const fresh = () => { const old = canvas; canvas = old.cloneNode(); old.replaceWith(canvas) }
const allHere = new Promise(ok => document.addEventListener('DOMContentLoaded', ok, { once: true }))   // all scripts have run
async function start() {
  const ask = new URLSearchParams(location.search)
  fur = window.Fur && !ask.has('plain') ? Fur(canvas, finger ? { hairs: 34000, segments: 4, shade: 768, width: 1.35 } : { hairs: 90000, segments: 5, shade: 1024, width: 1 }) : null
  if (fur) canvas.addEventListener('webglcontextlost', async () => { fur = null; fresh(); fur = await simple(); if (fur) { strip.width = strip.width; layout(); fur.letters(strip); still() } }, { once: true }); else { fresh(); fur = await simple() }
  try { await Promise.race([Promise.all([document.fonts.load('900 40px Schibsted', 'The'), document.fonts.load('500 20px Cinzel', 'S')]), new Promise(ok => setTimeout(ok, 1500))]) } catch {}
  if (!fur) { root.classList.remove('js'); return }
  let wait = 0; addEventListener('resize', () => { clearTimeout(wait); wait = setTimeout(() => { layout(); still() }, 80) })
  const go = () => requestAnimationFrame(t => { before = t; wind.last = scrollY; frame(t) })
  // For people who want no motion, it sits still, and is somewhere else when they have stopped scrolling.
  // The font can be here before places.js is, and then there would be nowhere to go.
  if (calm) { addEventListener('scroll', () => { clearTimeout(wait); wait = setTimeout(() => enter(best()), 90) }, { passive: true }); await allHere }
  if (!opening) return calm ? enter(best()) : go()
  strip.height = Math.round(clamp(parseFloat(getComputedStyle(title).fontSize) * 1.34 * Math.min(2, devicePixelRatio || 1), 64, 256)); strip.width = strip.height * Fur.LETTERS
  stage = opening; layout(); fur.letters(strip)
  for (const h of hands) { const b = handHome(h); h.x.x = b[0]; h.y.x = b[1]; h.x.v = h.y.v = 0 }
  new ResizeObserver(() => { if (stage === opening && (Math.abs(scene.clientHeight - at.H) > 1 || Math.abs(scene.clientWidth - at.W) > 1)) { layout(); still() } }).observe(scene)
  if (calm) { scene.classList.add('risen', 'seen'); lamp.on = true; lit(true); cord.long = 0; mood.base = { up: .62, low: -.46, pupil: .46, curve: .12, blush: 1, look: () => spot(at.W * .78, at.H * .44), lean: -.04 }; hands[1].to = () => ({ x: home.x + (at.wide ? 1.14 : .98), y: home.y - (at.wide ? .20 : .36), z: 1.28, a: UP + .2, curl: 0, grip: 0 }); say('Hi. I’m just looking.'); still(); return enter(best()) }
  if (scrollY > 40) { lightsOn('scroll') } else story = play(dark)
  let isOld = false, hasAsked = false; addEventListener('scroll', () => {
    if (!lamp.on && scrollY > 8 && now < 60 && !isOld) lightsOn('scroll'); if (lamp.on) isOld = true
    if (!hasAsked && lamp.on && stage === opening && scrollY > innerHeight * .09 && kevinRun && !mood.story && !mood.eat) { hasAsked = true; say('Where are you going?', 2.2); play(function* () { mood.react = { up: .9, low: -.8, pupil: .5, ear: .7, y: .06, look: you, hurry: 1.4 }; yield 1.6; mood.react = null }) }
  }, { passive: true })
  go()
  // The story counts drawn pictures. Where drawing is slow, nobody should sit in the dark for a minute: 8 seconds of looking are enough.
  let looked = 0; const late = setInterval(() => { if (scene.classList.contains('seen')) clearInterval(late); else if (!document.hidden && !cord.held && ++looked >= 8) lightsOn('late') }, 1000)
}
{ const name = document.title; document.addEventListener('visibilitychange', () => { document.title = document.hidden ? 'Kevin is alone with your code' : name }) }
// For places.js, and for anybody who opens the console. Hello!
window.lurk = {
  play, stop, acts, over, ease, clamp, smooth, mix, rnd, pick, mood, B, hands, at, lamp, cord, eyes, lids, sound, tune, scene, places, UP, DOWN, SHOCK, CALM, GONE, calm, finger, D, WALL,
  ledge, pop, under, above, tell, call, enter, say, blink, spot, you, pointer, place, toWorld, toPx, handHome, crumbs, attempt, pull, still, gulp, mouthAt,
  get now() { return now }, get home() { return home }, set home(h) { home = h }, get stage() { return stage }, get fur() { return fur }, get tongue() { return tongue }, set tongue(t) { tongue = t }, set caret(c) { caretAt = c }, get saidAt() { return saidAt }, get canvas() { return canvas },
  resize, mouse, colour, chew, swallow, burp, hide: () => fur.title(plate, -9, -9, 1, 1), alone: s => lastSign = now - s, stats: () => ({ place: stage?.name, level: tune.level, fine: Math.round(tune.fine), size: [canvas.width, canvas.height], S: at.S })
}
start()
})()
