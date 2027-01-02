// Pages to read: the buttons that copy a command, or a sentence for your agent.
document.querySelectorAll('.cmds dt, .back, .term').forEach(line => {
  const b = line.querySelector('button'), text = line.querySelector('code, q').textContent
  b.hidden = false; b.onclick = async () => { try { await navigator.clipboard.writeText(text); b.textContent = 'Copied' } catch { b.textContent = 'Couldn’t Copy' } setTimeout(() => b.textContent = 'Copy', 1800) }
})
