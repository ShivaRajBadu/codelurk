// The parts below the opening scene: the game with its eyes, the film, and the line to copy. Also used by the page of the game.
{
  const $ = s => document.querySelector(s), calm = matchMedia('(prefers-reduced-motion: reduce)').matches

  addEventListener('scroll', () => document.documentElement.classList.add('rolls'), { once: true, passive: true })

  const box = $('.box'), tell = (...what) => window.lurk?.tell(...what)
  if (box) {
    catchKevin(box, { on: Object.fromEntries(['round', 'fine', 'caught', 'missed', 'done'].map(k => [k, about => tell('quiz', k, about)])) })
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
