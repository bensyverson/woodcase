// S9 — the reveal, in the deck's own light: the stack comes back, and its planes are this
// deck's pages 1–8, beside the log of the writes that made them and the undo that would
// take the last one back.
const G9 = { ox: 1330, oy: 690, s: 0.58, gap: 80, u: 960, v: 540 };
const pages9 = [1, 2, 3, 4, 5, 6, 7, 8].map(n => ({ key: `page ${n}`, label: String(n), image: `./assets/iso-thumb-${n}.png` }));
const rows9 = LOG;
const size9 = 13, lh9 = 1.62;
const under9 = 136 + rows9.length * size9 * lh9;

const SLIDE = {
  name: 'S9 Reveal', index: 9, at: 8,
  parts: [
    ['Stack', [stack({ ...G9, planes: pages9 })]],
    ['Log', [
      text('Command', `$ TZ=UTC woodcase activity deck.pen -n ${rows9.length - 1}   (the last ${rows9.length - 1} of ${LOG_TOTAL} writes)`, 120, 96, { font: F.mono, size: 14, fill: C.ink3 }),
      mono('Rows', rows9, 120, 136, { size: size9, lh: lh9, fill: C.ink, color: (l, i) => i === 0 ? C.ink3 : null }),
    ]],
    ['Undo', [
      text('Command', UNDO[0], 120, under9 + 34, { font: F.mono, size: 14, fill: C.ink3 }),
      mono('Answer', UNDO.slice(1), 120, under9 + 64, { size: size9, lh: lh9, fill: C.signal }),
    ]],
    ['Caption', caption('Of course, this deck was built with Woodcase.',
      'Every page, and the log of every write that made it.',
      { width: 900 })],
  ],
};
