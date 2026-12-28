// Fiche d'essai. Un texte est accroché à une ligne (sa hauteur suit la mise en page) ou posé librement.
const sheet = document.querySelector<HTMLElement>('[data-sheet]')!;
const hint = document.querySelector<HTMLElement>('[data-hint]')!;
const lines = [...sheet.querySelectorAll<HTMLElement>('[data-line]')];
const REACH = 26; // distance maximale de calage, en pixels

interface Answer { el: HTMLElement; x: number; y: number; line?: HTMLElement; row: number }
const answers = new Map<HTMLElement, Answer>();

/** Lignes de base d'un élément, une par ligne affichée : sur téléphone une phrase peut en occuper deux. */
function baselines(line: HTMLElement): number[] {
  const top = sheet.getBoundingClientRect().top;
  if (line.classList.contains('rule')) return [line.getBoundingClientRect().bottom - top - 4];
  const style = getComputedStyle(line), height = parseFloat(style.lineHeight), size = parseFloat(style.fontSize);
  const box = line.getBoundingClientRect();
  return Array.from({ length: Math.max(1, Math.round(box.height / height)) }, (_, i) => box.top - top + i * height + height / 2 + size * 0.34);
}

function snap(x: number, y: number): Pick<Answer, 'y' | 'line' | 'row'> {
  const left = sheet.getBoundingClientRect().left;
  let best: Pick<Answer, 'y' | 'line' | 'row'> = { y: y + 6, row: 0 }, distance = REACH;
  for (const line of lines) {
    const box = line.getBoundingClientRect();
    if (x < box.left - left - 10 || x > box.right - left + 10) continue;
    baselines(line).forEach((base, row) => {
      const d = Math.abs(base - 6 - y);
      if (d < distance) { distance = d; best = { y: base, line, row }; }
    });
  }
  return best;
}

function place(a: Answer) {
  const rows = a.line && baselines(a.line);
  const y = rows ? rows[Math.min(a.row, rows.length - 1)] : a.y;
  const size = parseFloat(getComputedStyle(a.el).fontSize);
  a.el.style.left = `${a.x * sheet.clientWidth}px`;
  a.el.style.top = `${y - 14 - size * 0.36}px`; // hauteur de ligne de 28 px, centrée sur les lettres
}

function write(x: number, y: number, text = ''): Answer {
  const el = document.createElement('div');
  el.className = 'answer';
  el.spellcheck = false;
  el.setAttribute('role', 'textbox');
  el.setAttribute('aria-label', 'Texte écrit sur la fiche');
  el.style.color = document.querySelector<HTMLInputElement>('input[name=encre]:checked')!.value;
  el.textContent = text;
  const a: Answer = { el, x: x / sheet.clientWidth, ...snap(x, y) };
  answers.set(el, a);
  sheet.append(el);
  place(a);
  el.addEventListener('blur', () => {
    el.contentEditable = 'false';
    if (!el.textContent?.trim()) { answers.delete(el); el.remove(); }
  });
  el.addEventListener('keydown', (e) => {
    if (e.key === 'Escape' || e.key === 'Enter') { e.preventDefault(); el.blur(); }
  });
  return a;
}

function edit(el: HTMLElement) {
  el.contentEditable = 'true';
  el.focus({ preventScroll: true });
  const range = document.createRange();
  range.selectNodeContents(el);
  range.collapse(false);
  getSelection()?.removeAllRanges();
  getSelection()?.addRange(range);
}

let demo = 0;
let drag: { a: Answer; dx: number; dy: number; fromX: number; fromY: number; moved: boolean } | undefined;
const point = (e: MouseEvent) => {
  const box = sheet.getBoundingClientRect();
  return { x: e.clientX - box.left, y: e.clientY - box.top };
};

sheet.addEventListener('pointerdown', (e) => {
  clearInterval(demo);
  const el = (e.target as HTMLElement).closest<HTMLElement>('.answer'), a = el && answers.get(el);
  if (!a || a.el.isContentEditable) return;
  const p = point(e);
  drag = { a, dx: p.x - a.el.offsetLeft, dy: p.y - a.el.offsetTop, fromX: p.x, fromY: p.y, moved: false };
  a.el.setPointerCapture(e.pointerId);
});
sheet.addEventListener('pointermove', (e) => {
  if (!drag) return;
  const p = point(e);
  if (!drag.moved && Math.hypot(p.x - drag.fromX, p.y - drag.fromY) < 5) return;
  drag.moved = true;
  const x = Math.max(0, Math.min(sheet.clientWidth - 24, p.x - drag.dx));
  Object.assign(drag.a, { line: undefined, x: x / sheet.clientWidth }, snap(x, p.y - drag.dy + 14));
  place(drag.a);
});
let justDragged = false;
const drop = () => {
  if (drag?.moved) { justDragged = true; setTimeout(() => (justDragged = false)); hint.textContent = 'Le texte se cale sur la ligne la plus proche'; }
  drag = undefined;
};
sheet.addEventListener('pointerup', drop);
sheet.addEventListener('pointercancel', drop);

sheet.addEventListener('click', (e) => {
  if (justDragged) return;
  const target = e.target as HTMLElement, el = target.closest<HTMLElement>('.answer');
  if (el) { if (!el.isContentEditable) edit(el); return; }
  let { x, y } = point(e);
  if (e.detail === 0) { // au clavier : début du trou
    const box = target.getBoundingClientRect(), s = sheet.getBoundingClientRect();
    x = box.left - s.left + 8; y = box.bottom - s.top - 8;
  }
  edit(write(x, y).el);
  hint.textContent = 'Glissez un texte pour le déplacer';
});

document.querySelectorAll<HTMLInputElement>('input[name=encre]').forEach((input) => input.addEventListener('change', () => {
  const last = [...answers.keys()].pop();
  if (last) last.style.color = input.value;
}));
document.querySelector('[data-reset]')!.addEventListener('click', () => {
  clearInterval(demo);
  answers.forEach((a) => a.el.remove());
  answers.clear();
  hint.textContent = 'Cliquez sur la fiche et écrivez';
});
new ResizeObserver(() => answers.forEach(place)).observe(sheet);

// À l'arrivée, une première réponse s'écrit toute seule, une fois.
document.fonts.ready.then(() => {
  if (answers.size) return;
  const blank = sheet.querySelector<HTMLElement>('.row .blank')!.getBoundingClientRect(), s = sheet.getBoundingClientRect();
  const a = write(blank.left - s.left + 14, blank.bottom - s.top - 8), word = 'dort';
  if (matchMedia('(prefers-reduced-motion: reduce)').matches) { a.el.textContent = word; return; }
  a.el.classList.add('typing');
  let n = 0;
  demo = window.setInterval(() => {
    a.el.textContent = word.slice(0, ++n);
    if (n === word.length) { clearInterval(demo); setTimeout(() => a.el.classList.remove('typing'), 900); }
  }, 190);
  sheet.addEventListener('pointerdown', () => { a.el.textContent = word; a.el.classList.remove('typing'); }, { once: true });
});
