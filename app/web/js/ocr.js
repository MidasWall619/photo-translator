// Reading text in pictures, with Tesseract (WebAssembly), offline once a language is downloaded.
import { OCR_CODES, TESSDATA_URL, writtenWithoutSpaces } from './catalog.js';

const VENDOR = new URL('../vendor/tesseract/', import.meta.url);
let tesseractPromise;
let current = null; // { langs, worker }
let queue = Promise.resolve();

function tesseract() {
  tesseractPromise ||= import(new URL('tesseract.esm.min.js', VENDOR).href).then((m) => m.default || m);
  return tesseractPromise;
}

export function ocrLangs(lang) {
  return (OCR_CODES[lang] || ['eng']).filter((c) => !c.endsWith('_vert'));
}

async function workerFor(lang, onProgress) {
  const langs = ocrLangs(lang).join('+');
  if (current && current.langs === langs) return current.worker;
  if (current) { await current.worker.terminate(); current = null; }
  const T = await tesseract();
  const worker = await T.createWorker(langs, 1, {
    workerPath: new URL('worker.min.js', VENDOR).href,
    corePath: new URL('core/', VENDOR).href,
    workerBlobURL: false,
    langPath: TESSDATA_URL,
    gzip: false,
    cachePath: 'tessdata_fast',
    logger: (m) => { if (onProgress && /loading/.test(m.status) && m.progress) onProgress(m.progress); },
  });
  current = { langs, worker };
  return worker;
}

// Downloads the reading data for a language ahead of time.
export function prepareReading(lang, onProgress) {
  const job = queue.then(() => workerFor(lang, onProgress));
  queue = job.catch(() => {});
  return job;
}

// Reads a canvas and returns paragraphs: { text, box, lines, confidence }.
export function read(canvas, lang, onProgress) {
  const job = queue.then(async () => {
    const worker = await workerFor(lang, onProgress);
    const { data } = await worker.recognize(canvas, {}, { blocks: true, text: false });
    return paragraphs(data.blocks || [], lang);
  });
  queue = job.catch(() => {});
  return job;
}

// Tesseract's own paragraphs often split a sentence or join a heading to the
// text under it, so lines are regrouped: a line joins the one above when it is
// about the same size, close below it, and lined up with it.
export function paragraphs(blocks, lang) {
  const joiner = writtenWithoutSpaces(lang) ? '' : ' ';
  const lines = [];
  for (const block of blocks) {
    for (const para of block.paragraphs || []) {
      for (const l of para.lines || []) {
        const text = cleanLine(l.text);
        if (text && l.confidence >= 40 && hasLetters(text)) lines.push({ text, box: l.bbox, confidence: l.confidence });
      }
    }
  }
  const groups = [];
  for (const line of lines) {
    const g = groups[groups.length - 1];
    if (g && belongsTogether(g.lines[g.lines.length - 1], line)) g.lines.push(line);
    else groups.push({ lines: [line] });
  }
  return groups.map(({ lines: ls }) => {
    const text = ls.reduce((acc, l) => {
      if (!acc) return l.text;
      if (acc.endsWith('-') && /\p{Ll}/u.test(l.text[0])) return acc.slice(0, -1) + l.text;
      return acc + joiner + l.text;
    }, '');
    const box = ls.reduce((b, l) => ({
      x0: Math.min(b.x0, l.box.x0), y0: Math.min(b.y0, l.box.y0),
      x1: Math.max(b.x1, l.box.x1), y1: Math.max(b.y1, l.box.y1),
    }), { ...ls[0].box });
    const confidence = ls.reduce((n, l) => n + l.confidence, 0) / ls.length;
    return { text, box, lines: ls, confidence };
  });
}

export function belongsTogether(above, below) {
  const ha = above.box.y1 - above.box.y0, hb = below.box.y1 - below.box.y0;
  if (Math.max(ha, hb) / Math.max(1, Math.min(ha, hb)) > 1.3) return false;
  const gap = below.box.y0 - above.box.y1;
  if (gap < -0.5 * ha || gap > 0.9 * ha) return false;
  const leftAligned = Math.abs(below.box.x0 - above.box.x0) < 1.5 * ha;
  const centred = Math.abs((below.box.x0 + below.box.x1) - (above.box.x0 + above.box.x1)) / 2 < 1.5 * ha;
  return leftAligned || centred;
}

function cleanLine(s) {
  return (s || '').replace(/\s+/g, ' ').trim();
}

function hasLetters(s) {
  // At least two letters, or one ideograph/kana.
  const letters = s.match(/\p{L}/gu) || [];
  return letters.length >= 2 || /[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}]/u.test(s);
}
