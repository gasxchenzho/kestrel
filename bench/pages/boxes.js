// Writes the position of every marked target and every named control into the page,
// so bench/make.py can read exact ground truth from the same render it screenshots.
window.addEventListener('load', () => {
  const box = el => { const r = el.getBoundingClientRect(); return [Math.round(r.left), Math.round(r.top), Math.round(r.right), Math.round(r.bottom)]; };
  const name = el => (el.getAttribute('aria-label') || el.value || el.innerText || el.placeholder || '').trim().replace(/\s+/g, ' ');
  const targets = {};
  document.querySelectorAll('[data-t]').forEach(el => { targets[el.dataset.t] = box(el); });
  const controls = [...document.querySelectorAll('button, a, [role=button]')].map(el => ({ name: name(el), box: box(el) })).filter(c => c.name);
  const out = document.createElement('script');
  out.type = 'application/json'; out.id = 'kestrel-boxes';
  out.textContent = JSON.stringify({ targets, controls });
  document.body.appendChild(out);
});
