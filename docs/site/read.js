// Pages to read: the buttons that copy a command, or a sentence for your agent.
document.querySelectorAll('.cmds dt, .back, .term').forEach(line => {
  const b = line.querySelector('button'), text = line.querySelector('code, q').textContent
  b.hidden = false; b.onclick = async () => { try { await navigator.clipboard.writeText(text); b.textContent = 'Copied' } catch { b.textContent = 'Couldn’t Copy' } setTimeout(() => b.textContent = 'Copy', 1800) }
})

// The chart: a thin line follows the pointer or the arrow keys, and says what was on the scale that day. The numbers are in the table below it.
document.querySelectorAll('.chart').forEach(chart => {
  const rows = [...document.querySelectorAll('tr[data-x]')].map(r => [+r.dataset.x, ...[...r.children].map(c => c.textContent)]), put = (to, tag, name, text) => { const e = document.createElement(tag); e.className = name; if (text) e.textContent = text; to.append(e); return e }
  const hair = put(chart, 'span', 'hair'), dot = put(chart, 'span', 'dot'), tip = put(chart, 'div', 'tip'); let at = rows.length - 1
  dot.style.setProperty('--c', '#f0625a'); tip.setAttribute('role', 'status')
  const show = i => {
    if (i == null) return hair.hidden = dot.hidden = tip.hidden = true
    const [x, version, day, size, copilot, download] = rows[at = Math.max(0, Math.min(rows.length - 1, i))], mb = +size.replace(',', '')
    for (const e of [hair, dot, tip]) { e.hidden = false; e.style.setProperty('--x', x + '%') } dot.style.setProperty('--y', mb / 11.2 + '%')
    tip.classList.toggle('left', x > 50); tip.textContent = ''; put(tip, 'b', '', size + ' MB'); put(tip, 'div', '', version + ', ' + day)
    for (const [c, n, what] of [['#f0625a', copilot, 'Copilot'], ['#8a93a1', mb - copilot, 'everything else']]) { const l = put(tip, 'div', ''); put(l, 'i', '').style.setProperty('--c', c); l.append(`${n} MB ${what}`) }
    put(tip, 'div', '', download + ' MB to download')
  }
  show(null)
  const near = e => { const r = chart.getBoundingClientRect(), x = 100 * (e.clientX - r.left) / r.width; show(rows.reduce((b, row, i) => Math.abs(row[0] - x) < Math.abs(rows[b][0] - x) ? i : b, 0)) }
  chart.onpointermove = chart.onpointerdown = near; chart.onpointerleave = () => show(null); chart.onfocus = () => chart.matches(':focus-visible') && show(at); chart.onblur = () => show(null)
  chart.onkeydown = e => { const by = { ArrowLeft: -1, ArrowRight: 1 }[e.key]; if (by) { e.preventDefault(); show(at + by) } }
})
