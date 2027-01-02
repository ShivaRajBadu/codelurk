// The parts below the opening scene: the game with its eyes, the film, and the line to copy. Also used by the page of the game.
{
  const $ = s => document.querySelector(s), calm = matchMedia('(prefers-reduced-motion: reduce)').matches

  addEventListener('scroll', () => document.documentElement.classList.add('rolls'), { once: true, passive: true })

  const box = $('.box'), eyes = $('.eyes')
  if (box) {
    const pupils = eyes.querySelector('.pupil'); let rest = 0
    const look = (y, x) => { const r = eyes.getBoundingClientRect(), dx = x - r.left - r.width / 2, dy = y - r.top - r.height / 2, d = Math.hypot(dx, dy) || 1, far = Math.min(1, d / 220); pupils.style.transform = `translate(${dx / d * 78 * far}px, ${dy / d * 34 * far}px)` }
    const feel = what => { clearTimeout(rest); eyes.classList.toggle('wide', what === 'missed'); eyes.classList.toggle('glad', what !== 'missed'); rest = setTimeout(() => eyes.classList.remove('wide', 'glad'), 2200) }
    if (!calm) addEventListener('pointermove', e => look(e.clientY, e.clientX), { passive: true })
    catchKevin(box, { on: { look, feel } })
    // Somebody shared how it went for them.
    const before = ['Somebody merged all five. It can’t get worse.', 'Somebody caught Kevin once. Kevin likes that person.', 'Somebody caught Kevin twice. Three got through.', 'Somebody caught Kevin 3 out of 5 times.', 'Somebody caught Kevin 4 out of 5 times.', 'Somebody caught Kevin every single time.'][location.pathname.includes('/kevin') ? location.hash.slice(1) : '']
    if (before) $('.lead').textContent = before + ' Your turn: five of his edits, and one bad change in each.'
  }

  const film = $('.film'), play = film?.querySelector('button')
  if (film) {
    play.hidden = false
    // It is bigger than the whole page, so it only comes when somebody wants it.
    play.onclick = () => { const still = film.querySelector('img'), moving = new Image(); play.textContent = 'One moment'; play.disabled = true; moving.onload = () => { film.querySelector('source').remove(); still.src = moving.src; film.classList.add('plays') }; moving.onerror = () => { play.textContent = 'It didn’t come. Again?'; play.disabled = false }; moving.src = 'images/film-dark.webp' }
  }

  const copy = $('.copy')
  if (copy) { copy.hidden = false; copy.onclick = async () => { copy.textContent = await copied($('.line code').textContent) ? 'Copied' : 'Couldn’t Copy'; setTimeout(() => copy.textContent = 'Copy', 1800) } }

  // On a phone or a tablet there’s nothing to install, so the page goes to the Mac.
  const send = $('.send'), isMac = /Mac/.test(navigator.platform) && !navigator.maxTouchPoints
  if (send && !isMac && navigator.maxTouchPoints && navigator.share) {
    const go = e => { e.preventDefault(); navigator.share({ title: 'CodeLurk', text: 'The code editor that can’t edit. For Mac.', url: 'https://shivarajbadu.github.io/codelurk/#get' }).catch(() => {}) }
    send.hidden = false; send.onclick = go
    const main = $('.go .main'); main.textContent = 'Send to My Mac'; main.onclick = go
  }
}
