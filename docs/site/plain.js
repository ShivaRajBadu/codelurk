// The same creature for browsers without WebGL: a cut-out puppet. Its fur is painted once, hair by hair, on a few sheets, and the sheets
// are moved, turned and squashed by the same numbers from pose() in lurk.js. So the whole story works here, too.
// Loaded only when it is needed. Has the same functions as what Fur() returns.
(() => {
'use strict'
const TAU = Math.PI * 2, clamp = (x, a = 0, b = 1) => Math.min(b, Math.max(a, x)), smooth = (a, b, x) => { x = clamp((x - a) / (b - a)); return x * x * (3 - 2 * x) }, mix = (a, b, t) => a + (b - a) * t
const blend = (a, b, t) => a.map((v, i) => mix(v, b[i], t)), css = (v, a = 1) => `rgb(${v.map(x => Math.round(clamp(x, 0, 255))).join(' ')} / ${a})`
const RED = [214, 66, 74], GREEN = [58, 186, 98], CROWN = [203, 198, 190], SIDE = [104, 103, 112], MASK = [52, 52, 60], SNOUT = [214, 203, 184], ROSE = [205, 128, 122], PAW = [66, 67, 76], CREAM = '#F5F2EA'

window.Plain = function (canvas) {
  const c = canvas.getContext('2d'); if (!c) return null
  const { EYE, MOUTH, LETTERS, random } = Fur, rnd = random(7), R = (a, b) => a + (b - a) * rnd(), U = 250

  // One hair: thick at the root, a point at the tip, bent on the way
  const hair = (x, px, py, dx, dy, w, bend, colour) => { const l = Math.hypot(dx, dy) || 1, nx = -dy / l, ny = dx / l, mx = px + dx * .5 + nx * bend, my = py + dy * .5 + ny * bend; x.fillStyle = colour; x.beginPath(); x.moveTo(px - nx * w, py - ny * w); x.quadraticCurveTo(mx - nx * w * .8, my - ny * w * .8, px + dx, py + dy); x.quadraticCurveTo(mx + nx * w * .8, my + ny * w * .8, px + nx * w, py + ny * w); x.fill() }
  const sheet = (x0, y0, w, h) => { const e = document.createElement('canvas'); e.width = w * U; e.height = h * U; const x = e.getContext('2d'); x.setTransform(U, 0, 0, -U, -x0 * U, (y0 + h) * U); return { e, x, x0, y0, w, h } }   // y goes up
  const half = y => { if (y >= 0) return 1.04 * Math.sqrt(Math.max(0, 1 - y * y)); const v = Math.min(1, -y / 1.7), q = Math.sqrt(1 - v * v); return 1.04 * q ** .35 * (1 + .15 * smooth(0, 1, v)) }
  const sheets = { body: sheet(-1.6, -1.75, 3.2, 3.2), face: sheet(-1.1, -1, 2.2, 2.15), ears: [-1, 1].map(() => sheet(-.34, -.16, .68, 1.0)) }
  function* paint() {
    { const x = sheets.body.x; x.fillStyle = css(blend(MASK, [0, 0, 0], .45)); x.beginPath(); for (let i = 0; i <= 60; i++) { const y = mix(-1.62, .985, i / 60); x.lineTo(half(y) * .97, y) } for (let i = 60; i >= 0; i--) { const y = mix(-1.62, .985, i / 60); x.lineTo(-half(y) * .97, y) } x.fill() }
    // From the floor up, like the tiles of a roof
    for (const [s, n] of [[sheets.body, 9000], [sheets.face, 5200]]) {
      const face = s === sheets.face, all = Array.from({ length: n }, () => { const y = face ? R(-.86, 1) : R(-1.5, .99); return [face ? R(-.95, .95) : R(-1, 1) * half(y), y] }).sort((a, b) => a[1] - b[1])
      for (let i = 0; i < n; i++) {
        if (i % 250 === 249) yield
        const [x, y] = all[i], ax = Math.abs(x), w = half(y) || .01, z = Math.sqrt(Math.max(0, 1 - (x / w) ** 2)), top = smooth(.45, 1, y), eye = Math.hypot(ax - EYE.x, y - EYE.y), lips = Math.hypot(Math.max(0, ax - MOUTH.w * .8), y - MOUTH.y)
        const mask = smooth(.66, .4, Math.hypot((ax - .43) * .82, (y - .24 + (ax - .36) * .3) * 1.12)), snout = smooth(.56, .30, Math.hypot(x * .85, (y - MOUTH.y) * 1.25)); if (face && mask < .05 && snout < .05) continue
        if (eye < EYE.r * .98) continue
        let fx = mix(x * .55, x * 1.6 + .15, top) + (1 - z) * Math.sign(x) * .9, fy = mix(-1, .5 + .9 * (1 - z), top)
        const e = (1 - smooth(.3, .78, eye)) * 3, m = (1 - smooth(.05, .5, lips)) * 2.4; fx += (x - Math.sign(x) * EYE.x) / (eye || 1) * e + x * .6 / (lips + .05) * m * .5; fy += (y - EYE.y) / (eye || 1) * e + (y - MOUTH.y) / (lips + .05) * m * .7
        const l = Math.hypot(fx, fy) || 1, long = .30 * R(.75, 1.15) * mix(.36, 1, smooth(.33, .75, eye)) * mix(.34, 1, smooth(.03, .4, lips)) * (rnd() < .02 ? 1.5 : 1), t = R(-.28, .28), cx = (fx * Math.cos(t) - fy * Math.sin(t)) / l * long, cy = (fx * Math.sin(t) + fy * Math.cos(t)) / l * long
        let colour = blend(SIDE, CROWN, smooth(-.3, .75, y * .9 + z * .35 + x * .12)); colour = blend(colour, MASK, mask * .95); colour = blend(colour, SNOUT, snout); const edge = (1 - z) ** 1.5 * smooth(.95, .3, y)
        const tone = R(.60, 1.14) * mix(.55, 1, smooth(-1.3, .1, y)) * (rnd() < .3 ? .6 : 1); colour = blend(colour, x < 0 ? RED : GREEN, edge * .8).map(v => v * tone); if (face) { const a = Math.max(mask, snout); if (rnd() > a * 1.4) continue }
        hair(s.x, x, y, cx, cy, R(.006, .011), R(-.03, .03), css(colour))
      }
    }
    for (const i of [0, 1]) { const x = sheets.ears[i].x, edge = i ? GREEN : RED
      x.strokeStyle = css(blend(PAW, [0, 0, 0], .4)); x.lineCap = 'round'; x.lineWidth = .17; x.beginPath(); x.moveTo(0, 0); x.lineTo(0, .46); x.stroke()
      for (let k = 0; k < 900; k++) { const t = (k / 900) ** .9, y = t * .56, w = .115 * Math.sin(Math.PI * Math.min(1, .25 + t * .72)), q = R(-1, 1), inner = Math.abs(q) < .55 && t < .7; hair(x, q * w, y, q * .09 + R(-.03, .03), mix(.10, .22, t) * R(.7, 1.2), R(.005, .009), R(-.01, .01), (tone => css(blend(inner ? ROSE : CROWN, edge, (i ? q : -q) > .4 ? .75 : 0).map(v => v * tone)))(R(.6, 1.1) * mix(1, .7, t))) } }
    yield
  }

  const painting = paint(), tufts = Array.from({ length: 70 }, () => { const a = R(-1.25, 1.25); return { x: Math.sin(a) * 1.0, y: Math.cos(a) * .97, a: a * .8 + R(-.35, .35), l: R(.14, .30), p: R(0, 9) } }), bristles = Array.from({ length: 34 }, () => [R(0, 1), R(-1, 1), R(.7, 1.25), R(-.3, .3)])
  let done = false, hole = null, ink = null, light = -1
  return {
    plain: true, pixels: 2e6, count: 0, get eyes() { return done }, get coat() { return done },
    load(ms) { const until = performance.now() + ms; while (!done && performance.now() < until) done = painting.next().done },
    title(picture, x, y, w, h) { hole = [picture, x, y, w, h] },
    letters(picture) { ink ||= document.createElement('canvas'); ink.width = picture.width; ink.height = picture.height; const x = ink.getContext('2d'); x.drawImage(picture, 0, 0); x.globalCompositeOperation = 'source-in'; x.fillStyle = CREAM; x.fillRect(0, 0, ink.width, ink.height) },
    reset() {},
    draw(s, share, only) {
      if (!done || only) return
      const room = s.uRoom[0], paw = room ? PAW : blend(PAW, [255, 255, 255], .16), W = s.width, H = s.height, dpr = canvas.width / W, [camX, camY, D, wall] = s.uCam, k = s.scale * D / (D - wall), on = s.light, glow = s.uTone[3]
      const P = (x, y, z) => { const f = (D - wall) / (D - z); return [W / 2 + k * (camX + (x - camX) * f), H / 2 - k * (camY + (y - camY) * f)] }, K = z => s.scale * D / (D - z)
      const [bx, by, bz, roll] = s.uB0, [yaw, pitch, sy, breath] = s.uB1, wide = (1 + s.uB2[0] * .7 + breath * .014) / Math.sqrt(sy), turnX = Math.sin(yaw) * .82, turnY = -Math.sin(pitch) * .82
      const local = f => { c.save(); c.translate(...P(bx, by - .9, bz)); c.rotate(-roll); c.scale(K(bz), K(bz)); f(); c.restore() }, up = y => -((y + 1.3) * sy - 1.3 + .9)   // the body's own space, with y down
      const put = (a, dx = 0, dy = 0) => c.drawImage(a.e, a.x0 * wide + dx, up(a.y0 + a.h) - dy, a.w * wide, a.h * sy)
      const limb = (i, r = 1) => { const a = s.uCA.slice(i * 4, i * 4 + 4), b = s.uCB.slice(i * 4, i * 4 + 4); return { a: P(...a.slice(0, 3)), b: P(...b.slice(0, 3)), ra: a[3] * K(a[2]) * r, rb: b[3] * K(b[2]) * r } }
      const capsule = (l, colour) => { const d = Math.atan2(l.b[1] - l.a[1], l.b[0] - l.a[0]); c.fillStyle = colour; c.beginPath(); c.arc(...l.a, l.ra, d + TAU / 4, d + TAU * .75); c.arc(...l.b, l.rb, d - TAU / 4, d + TAU / 4); c.fill(); return d }
      const fuzzy = (l, n, long, base) => { const d = capsule(l, css(base.map(v => v * .42 * mix(.1, 1, on)))), cs = Math.cos(d), sn = Math.sin(d); for (const shade of [.75, 1.2]) { c.strokeStyle = css(base.map(v => v * shade * mix(.03, 1, on))); c.lineWidth = Math.max(.8, K(1) * .008); c.beginPath(); for (let i = shade > 1 ? 1 : 0; i < n; i += 2) { const [t, q, f, j] = bristles[i % bristles.length], r = mix(l.ra, l.rb, t) * q, x = mix(l.a[0], l.b[0], t) - sn * r, y = mix(l.a[1], l.b[1], t) + cs * r, g = long * f * K(1); c.moveTo(x, y); c.lineTo(x + (cs * .9 - sn * (q * .5 + j)) * g, y + (sn * .9 + cs * (q * .5 + j)) * g) } c.stroke() } return d }
      c.setTransform(dpr, 0, 0, dpr, 0, 0); c.globalCompositeOperation = 'source-over'; c.globalAlpha = 1; c.clearRect(0, 0, W, H); c.lineCap = c.lineJoin = 'round'

      // ears, body, and the face a little in front of it
      for (const i of [0, 1]) { const o = (12 + i) * 4, a = P(...s.uCA.slice(o, o + 3)), b = P(...s.uCB.slice(o, o + 3)), l = Math.hypot(b[0] - a[0], b[1] - a[1]) / .54; c.save(); c.translate(...a); c.rotate(Math.atan2(b[0] - a[0], a[1] - b[1])); const q = sheets.ears[i]; c.drawImage(q.e, q.x0 * K(.1), -(q.y0 + q.h) * l, q.w * K(.1), q.h * l); c.restore() }
      local(() => {
        put(sheets.body); c.lineWidth = .009; c.strokeStyle = css(CROWN.map(v => v * .8), .55); c.beginPath()
        for (const t of tufts) { const a = t.a + Math.sin(s.uTime * 1.3 + t.p) * .09 - roll * .8 - s.uB0[3] * .4, x = t.x * wide, y = up(t.y); c.moveTo(x, y); c.quadraticCurveTo(x + Math.sin(t.a) * t.l * .5, y - Math.cos(t.a) * t.l * .5, x + Math.sin(a) * t.l, y - Math.cos(a) * t.l) } c.stroke()
        put(sheets.face, turnX * .8, turnY * .8)
        for (const [side, puff] of [[-1, s.uM1[0]], [1, s.uM1[1]]]) { const blush = s.uSide[3] * .5, x = side * .5 * wide + turnX, y = up(-.12) - turnY, r = .24 + puff * .6, g = c.createRadialGradient(x, y, 0, x, y, r); g.addColorStop(0, `rgb(238 112 112 / ${blush})`); g.addColorStop(1, 'rgb(238 112 112 / 0)'); c.fillStyle = g; c.fillRect(x - r, y - r, r * 2, r * 2) }
      })
      for (const i of [5, 11]) { const l = limb(i); if (s.uPalm[i > 5 ? 1 : 0] > .05 || s.uCA[i * 4 + 1] > by - .6) fuzzy({ a: l.b, b: l.a, ra: l.rb, rb: l.ra }, 34, .13, SIDE) }
      // in the dark only an outline is left
      c.globalCompositeOperation = 'source-atop'; if (on < .99) { c.fillStyle = `rgb(3 3 5 / ${(1 - on) * .97})`; c.fillRect(0, 0, W, H) }

      // mouth
      c.globalCompositeOperation = 'source-over'
      const mouthX = Math.sin(yaw) * .98, mouthY = -Math.sin(pitch) * .98, [open, width, curve, my] = s.uM0, lip = x => my + curve * (x * x / (width * width) - .35), gape = x => open * Math.sqrt(Math.max(0, 1 - (x / width) ** 2)), shown = Math.max(on, glow * .1)
      local(() => {
        const path = () => { c.beginPath(); for (let i = -12; i <= 12; i++) { const x = i / 12 * width; c.lineTo(x * wide + mouthX, up(lip(x) + gape(x) * .4) - mouthY) } for (let i = 12; i >= -12; i--) { const x = i / 12 * width; c.lineTo(x * wide + mouthX, up(lip(x) - gape(x)) - mouthY) } c.closePath() }
        c.globalAlpha = shown; c.strokeStyle = '#1b1718'; c.lineWidth = .03; path(); c.stroke()
        if (open > .02) { c.save(); path(); c.clip(); const y = up(my) - mouthY, g = c.createLinearGradient(0, y - open * .5, 0, y + open); g.addColorStop(0, '#1c0506'); g.addColorStop(1, '#5c1216'); c.fillStyle = g; c.fillRect(-2, -3, 4, 5); c.fillStyle = '#d4545a'; c.beginPath(); c.ellipse(mouthX, up(my - open * 1.02) - mouthY, width * .66, open * .44, 0, 0, TAU); c.fill(); c.fillStyle = '#a32a30'; c.beginPath(); c.ellipse(mouthX, up(my + open * .22) - mouthY, .034, .02 + open * .2, 0, 0, TAU); c.fill(); c.restore() }
      })
      c.globalAlpha = on; for (const i of [0, 1]) { const o = i * 4, q = s.uTooth[o + 3] * K(1), [x, y] = P(...s.uTooth.slice(o, o + 3)), g = c.createLinearGradient(0, y - q, 0, y + q); g.addColorStop(0, '#f3ead6'); g.addColorStop(1, '#cfb489'); c.fillStyle = g; c.beginPath(); c.roundRect(x - q * .68, y - q * .62, q * 1.36, q * 1.82, [q * .2, q * .2, q * .5, q * .5]); c.fill() }

      // eyes: a ball, a pupil, and the two lids of the icon
      c.globalAlpha = 1; const see = Math.max(on, glow)
      for (const i of [0, 1]) {
        const o = i * 4, [ex, ey, ez, er] = s.uEye.slice(o, o + 4), [dx, dy, dz, size] = s.uGaze.slice(o, o + 4), [u1, l1, tilt] = s.uLid.slice(o, o + 3), shut = u1 - l1 < .1, lu = shut ? (u1 + l1) / 2 - .02 : u1, ll = shut ? (u1 + l1) / 2 + .02 : l1, r = er * K(ez) * 1.01, inner = i ? -1 : 1
        c.save(); c.translate(...P(ex, ey, ez)); c.rotate(-roll); c.fillStyle = `rgb(8 8 10 / ${on * .8})`; c.beginPath(); c.arc(0, 0, r * 1.07, 0, TAU); c.fill(); c.beginPath(); c.arc(0, 0, r, 0, TAU); c.save(); c.clip()
        const g = c.createRadialGradient(r * .15, -r * .2, r * .1, 0, 0, r * 1.05); g.addColorStop(0, '#fbf6ea'); g.addColorStop(.7, '#efe8d8'); g.addColorStop(1, '#a89c8a'); c.fillStyle = '#000'; c.fillRect(-r, -r, 2 * r, 2 * r); c.globalAlpha = see; c.fillStyle = g; c.fillRect(-r, -r, 2 * r, 2 * r)
        if (on > .05) { const q = c.createLinearGradient(-r, 0, r, 0); q.addColorStop(0, 'rgb(240 80 74 / .75)'); q.addColorStop(.3, 'rgb(240 80 74 / 0)'); q.addColorStop(.7, 'rgb(70 200 100 / 0)'); q.addColorStop(1, 'rgb(70 200 100 / .6)'); c.fillStyle = q; c.fillRect(-r, -r, 2 * r, 2 * r) }
        const a = Math.atan2(-dy, dx), n = Math.hypot(dx, dy), far = Math.cos(size) * r * n, big = Math.sin(size) * r; c.save(); c.rotate(roll); c.fillStyle = '#14171C'; c.beginPath(); c.ellipse(Math.cos(a) * far, Math.sin(a) * far, big * Math.max(.3, dz), big, a, 0, TAU); c.fill()
        c.fillStyle = '#fff'; c.globalAlpha = see * .96; c.beginPath(); c.ellipse(dx * r * .5 + r * .16, -dy * r * .5 - r * .30, r * .135, r * .12, .4, 0, TAU); c.fill(); c.globalAlpha = on * .28; c.beginPath(); c.arc(dx * r * .6 - r * .18, -dy * r * .6 + r * .20, r * .10, 0, TAU); c.fill(); c.restore(); c.restore()
        for (const [h, side, main, edge] of [[lu, 1, [232, 92, 90], [255, 158, 148]], [ll, -1, [44, 160, 74], [98, 222, 122]]]) {
          if (h * side > .97) continue; const lit = Math.max(on, .03), y = q => -(h + tilt * q * inner + s.uArch * .4) * r, mid = -(h + s.uArch * 1.0 + side * .02) * r, w = Math.sqrt(Math.max(.02, 1 - h * h)) * r * 1.04
          c.globalAlpha = 1; c.beginPath(); c.moveTo(-w, y(-1)); c.quadraticCurveTo(0, mid * 2 - (y(-1) + y(1)) / 2, w, y(1)); const from = Math.atan2(y(1), w), to = Math.atan2(y(-1), -w); c.arc(0, 0, r * 1.045, from, to, side > 0); c.closePath(); const g2 = c.createLinearGradient(0, side * -r, 0, side * r * .2); g2.addColorStop(0, css(main.map(v => v * .74 * lit))); g2.addColorStop(1, css(main.map(v => v * lit))); c.fillStyle = g2; c.fill()
          c.beginPath(); c.moveTo(-w, y(-1)); c.quadraticCurveTo(0, mid * 2 - (y(-1) + y(1)) / 2, w, y(1)); c.strokeStyle = css(blend(main, edge, on).map(v => v * Math.max(on, glow * .62))); c.lineWidth = r * .085; c.stroke()
        }
        c.restore()
      }

      // the headline is in front of all that, and lower down the creature is lost in the dark
      c.globalCompositeOperation = 'destination-out'
      { const a = P(0, s.uTone[1], 0)[1], b = P(0, s.uTone[2], 0)[1], g = c.createLinearGradient(0, a, 0, b); g.addColorStop(0, 'rgb(0 0 0 / 0)'); g.addColorStop(1, '#000'); c.fillStyle = g; c.fillRect(0, a, W, H - a) }
      if (hole && on > .02) c.drawImage(...hole)
      // the lamp's light on the wall, but not on Kevin's window. Further down the page there is no wall.
      c.globalCompositeOperation = 'destination-over'
      const [lx, ly] = s.uBeam, S = s.scale
      if (room > .01) { c.save(); const [hx, hy, hw, hh] = s.uHole; if (hw) { c.beginPath(); c.rect(0, 0, W, H); c.roundRect(hx, hy, hw, hh, 11); c.clip('evenodd') } const px = s.uRoom[2] + S * (.55 + s.uBeam[2] * 2.4), py = s.uRoom[3] - S * .25, g = c.createRadialGradient(px, py, 0, px, py, S * 2.4); g.addColorStop(0, `rgb(255 178 104 / ${.17 * on})`); g.addColorStop(1, 'rgb(255 178 104 / 0)'); c.fillStyle = g; c.fillRect(0, 0, W, H); c.restore() }
      c.globalCompositeOperation = 'source-over'

      // hands: fingers with claws, and pads on the inner side
      for (let i = 0; i < 8; i++) { const [x, y, z, q] = s.fingers.slice(i * 4, i * 4 + 4); if (q > .001) { const p = P(x, y, z), r = q * K(z); c.fillStyle = `rgb(0 0 0 / ${.3 * on})`; c.beginPath(); c.ellipse(p[0], p[1], r * 1.1, r * 1.5, 0, 0, TAU); c.fill() } }
      for (const n of [0, 1]) {
        const palm = s.uPalm[n]; for (const i of palm > .3 ? [4, 0, 1, 2, 3] : [4, 3, 2, 1, 0]) {
          const l = limb(n * 6 + i, i === 4 ? 1.1 : .96), d = Math.atan2(l.b[1] - l.a[1], l.b[0] - l.a[0])
          if (i < 4) { c.save(); c.translate(l.b[0] + Math.cos(d) * l.rb * 1.05, l.b[1] + Math.sin(d) * l.rb * 1.05); c.rotate(d); c.fillStyle = css([70, 56, 52].map(v => v * mix(.05, 1, on))); c.beginPath(); c.ellipse(0, 0, l.rb * .62, l.rb * .42, 0, 0, TAU); c.fill(); c.restore() }
          fuzzy(l, i === 4 ? 34 : 22, i === 4 ? .05 : .03, paw)
          if (palm > .05) { c.save(); c.globalAlpha = palm * on; c.fillStyle = css(ROSE); c.translate(...(i === 4 ? [(l.a[0] + l.b[0]) / 2, (l.a[1] + l.b[1]) / 2] : [mix(l.a[0], l.b[0], .95), mix(l.a[1], l.b[1], .95)])); c.rotate(d); c.beginPath(); c.ellipse(0, 0, i === 4 ? Math.hypot(l.b[0] - l.a[0], l.b[1] - l.a[1]) * .5 + l.ra * .55 : l.rb * .78, i === 4 ? l.ra * .62 : l.rb * .66, 0, 0, TAU); c.fill(); c.restore() }
        }
      }
      if (s.tongue) {
        const t = s.uTongue, at = q => { const f = 1 - q, w = [f * f * f, 3 * f * f * q, 3 * f * q * q, q * q * q]; return P(...[0, 1, 2].map(j => w.reduce((v, x, i) => v + x * t[i * 4 + j], 0))) }, r = q => mix(mix(t[3], t[7], smooth(0, .6, q)), t[15], smooth(.72, .93, q)) * K(1)
        for (const [grow, colour, off] of [[1.14, '#a33a42', 0], [1, '#ea7178', 0], [.3, '#f8a9a6', .42]]) { c.strokeStyle = colour; for (let i = 1; i < 14; i++) { const a = at(i / 14), b = at((i + 1) / 14), w = r((i + .5) / 14); c.lineWidth = w * 2 * grow; c.beginPath(); c.moveTo(a[0], a[1] - off * w); c.lineTo(b[0], b[1] - off * w); c.stroke() } }
      }
      if (s.typed && ink) for (let i = 0; i < LETTERS; i++) { const [x, y, z, q] = s.uBox.slice(i * 4, i * 4 + 4), [spin, squash, , alpha] = s.uTurn.slice(i * 4, i * 4 + 4); if (q > .001 && alpha > 0) { const r = q * K(z), e = ink.height; c.save(); c.globalAlpha = alpha; c.translate(...P(x, y, z)); c.rotate(-spin); c.scale(1 + squash, 1 - squash * .7); c.drawImage(ink, i * e, 0, e, e, -r, -r, r * 2, r * 2); c.restore() } }
      if (s.bits) { c.fillStyle = CREAM; for (let i = 0; i < s.bits.length; i += 4) if (s.bits[i + 3] > .001) { const [x, y] = P(s.bits[i], s.bits[i + 1], s.bits[i + 2]), q = s.bits[i + 3] * K(1); c.fillRect(x - q / 2, y - q / 2, q, q) } }

      // the lamp
      c.save(); c.translate(...P(...s.uLamp.slice(0, 3))); c.rotate(-s.uLamp[3]); c.scale(K(s.uLamp[2]), K(s.uLamp[2]))
      { const [cable, z] = s.uCable, shade = [18, 24, 24].map(v => v * mix(.25, 1.6, on)); c.strokeStyle = css(shade); c.lineWidth = .014; c.beginPath(); c.moveTo(0, -1); c.lineTo(0, cable); c.stroke()
        c.fillStyle = css([255, 214, 140].map(v => v * mix(.05, 1, on))); c.beginPath(); c.ellipse(0, cable + .36, .42 * z, .075 * z, 0, 0, TAU); c.fill(); if (on > .1) { c.fillStyle = '#fffbe8'; c.beginPath(); c.ellipse(0, cable + .36, .12 * z, .05 * z, 0, 0, TAU); c.fill() }
        const g = c.createLinearGradient(-.43 * z, 0, .43 * z, 0); g.addColorStop(0, css(blend(shade, RED, .45 * on))); g.addColorStop(.3, css(shade)); g.addColorStop(.7, css(shade)); g.addColorStop(1, css(blend(shade, GREEN, .45 * on))); c.fillStyle = g
        c.beginPath(); for (const m of [-1, 1]) for (let i = 0; i <= 12; i++) { const q = (m < 0 ? 12 - i : i) / 12; c.lineTo(m * (.055 + .375 * Math.sin(q * TAU / 4) ** 1.15) * z, cable + .11 + .25 * (1 - Math.cos(q * TAU / 4))) } c.quadraticCurveTo(0, cable + .30, -.43 * z, cable + .36); c.fill(); c.fillRect(-.045 * z, cable, .09 * z, .13) }
      c.restore()
      // light in the air, and the shine of the eyes in the dark
      c.globalCompositeOperation = 'lighter'
      if (room > .01) { c.save(); c.translate(lx, ly); c.rotate(-s.uBeam[2]); const g = c.createLinearGradient(0, 0, 0, S * 1.9); g.addColorStop(0, `rgb(255 178 104 / ${.02 * on})`); g.addColorStop(1, 'rgb(255 178 104 / 0)'); c.fillStyle = g; for (let i = 0; i < 9; i++) { const q = .55 + i * .065; c.beginPath(); c.moveTo(-S * .32 * q, 0); c.lineTo(S * .32 * q, 0); c.lineTo(S * 1.4 * q, S * 1.9); c.lineTo(-S * 1.4 * q, S * 1.9); c.fill() } const q = c.createRadialGradient(0, 0, 0, 0, 0, S * .7); q.addColorStop(0, `rgb(255 190 120 / ${.42 * on})`); q.addColorStop(.3, `rgb(255 190 120 / ${.12 * on})`); q.addColorStop(1, 'rgb(255 190 120 / 0)'); c.fillStyle = q; c.fillRect(-S, -S, S * 2, S * 2); c.restore() }
      for (const i of [0, 3]) { const [x, y, q] = s.uHalo.slice(i, i + 3); if (q > .01) { const g = c.createRadialGradient(x, y, 0, x, y, S * .9); g.addColorStop(0, `rgb(255 243 216 / ${.13 * q})`); g.addColorStop(1, 'rgb(255 243 216 / 0)'); c.fillStyle = g; c.fillRect(x - S, y - S, S * 2, S * 2) } }
      c.globalCompositeOperation = 'source-over'
    }
  }
}
})()
