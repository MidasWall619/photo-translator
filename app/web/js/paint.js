// Paints translations over the original words, in the sign's own colours.
import { writtenWithoutSpaces } from './catalog.js';

const luminance = ([r, g, b]) => {
  const ch = (v) => { v /= 255; return v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4; };
  return 0.2126 * ch(r) + 0.7152 * ch(g) + 0.0722 * ch(b);
};

export function contrast(a, b) {
  const [l1, l2] = [luminance(a), luminance(b)].sort((x, y) => y - x);
  return (l1 + 0.05) / (l2 + 0.05);
}

// Splits pixels into paper and ink by brightness (Otsu's method).
// The paper is the larger group. Returns { paper, ink } as [r, g, b].
export function paperAndInk(pixels) {
  const n = pixels.length / 4;
  if (!n) return { paper: [255, 255, 255], ink: [0, 0, 0] };
  const hist = new Array(256).fill(0);
  const lum = new Uint8Array(n);
  for (let i = 0; i < n; i++) {
    const v = (pixels[i * 4] * 0.299 + pixels[i * 4 + 1] * 0.587 + pixels[i * 4 + 2] * 0.114) | 0;
    lum[i] = v; hist[v]++;
  }
  let sum = 0;
  for (let t = 0; t < 256; t++) sum += t * hist[t];
  let sumB = 0, wB = 0, best = 0, threshold = 127;
  for (let t = 0; t < 256; t++) {
    wB += hist[t];
    if (!wB) continue;
    const wF = n - wB;
    if (!wF) break;
    sumB += t * hist[t];
    const mB = sumB / wB, mF = (sum - sumB) / wF;
    const between = wB * wF * (mB - mF) ** 2;
    if (between > best) { best = between; threshold = t; }
  }
  const dark = [0, 0, 0, 0], light = [0, 0, 0, 0];
  for (let i = 0; i < n; i++) {
    const g = lum[i] <= threshold ? dark : light;
    g[0] += pixels[i * 4]; g[1] += pixels[i * 4 + 1]; g[2] += pixels[i * 4 + 2]; g[3]++;
  }
  const mean = (g) => (g[3] ? [g[0] / g[3], g[1] / g[3], g[2] / g[3]].map(Math.round) : null);
  const [paperGroup, inkGroup] = light[3] >= dark[3] ? [light, dark] : [dark, light];
  const paper = mean(paperGroup) || [255, 255, 255];
  let ink = mean(inkGroup) || [0, 0, 0];
  // Keep the words readable even on a busy photo.
  if (contrast(paper, ink) < 4.5) ink = contrast(paper, [0, 0, 0]) >= contrast(paper, [255, 255, 255]) ? [0, 0, 0] : [255, 255, 255];
  return { paper, ink };
}

// Breaks text into lines no wider than maxWidth. Long words, and languages
// without spaces, break between characters.
export function wrap(text, maxWidth, measure, noSpaces = false) {
  const tokens = noSpaces ? [...text] : text.split(/\s+/).filter(Boolean);
  const sep = noSpaces ? '' : ' ';
  const lines = [];
  let line = '';
  for (const token of tokens) {
    const candidate = line ? line + sep + token : token;
    if (measure(candidate) <= maxWidth) { line = candidate; continue; }
    if (line) lines.push(line);
    if (measure(token) <= maxWidth) { line = token; continue; }
    // A single word wider than the box: split it.
    line = '';
    for (const ch of token) {
      if (line && measure(line + ch) > maxWidth) { lines.push(line); line = ch; } else line += ch;
    }
  }
  if (line) lines.push(line);
  return lines;
}

// The biggest font size (up to maxSize) at which the text fits the box.
export function fit(text, width, height, measureAt, { maxSize, minSize = 6, noSpaces = false, lineGap = 1.15 }) {
  let lo = minSize, hi = Math.max(minSize, maxSize), best = null;
  for (let i = 0; i < 12 && lo <= hi; i++) {
    const size = (lo + hi) / 2;
    const lines = wrap(text, width, (s) => measureAt(s, size), noSpaces);
    const fits = lines.length * size * lineGap <= height && lines.every((l) => measureAt(l, size) <= width);
    if (fits) { best = { size, lines }; lo = size + 0.25; } else hi = size - 0.25;
  }
  return best || { size: minSize, lines: wrap(text, width, (s) => measureAt(s, minSize), noSpaces) };
}

const FONT = 'system-ui, -apple-system, "Segoe UI", Roboto, "Noto Sans", "Noto Sans CJK JP", sans-serif';

// Paints each paragraph's translation onto ctx. `source` is the canvas the
// paragraphs were read from; `scale` maps its coordinates to ctx.
export function paintTranslations(ctx, source, items, targetLang, scale = 1) {
  const sctx = source.getContext('2d', { willReadFrequently: true });
  const noSpaces = writtenWithoutSpaces(targetLang);
  for (const item of items) {
    if (!item.translation) continue;
    const b = item.box;
    const w = b.x1 - b.x0, h = b.y1 - b.y0;
    if (w < 4 || h < 4) continue;
    const { paper, ink } = paperAndInk(sctx.getImageData(b.x0, b.y0, w, h).data);
    const pad = Math.max(2, h * 0.08);
    const x = (b.x0 - pad) * scale, y = (b.y0 - pad) * scale;
    const bw = (w + pad * 2) * scale, bh = (h + pad * 2) * scale;
    ctx.fillStyle = `rgb(${paper})`;
    ctx.beginPath();
    ctx.roundRect ? ctx.roundRect(x, y, bw, bh, Math.min(8, bh / 6)) : ctx.rect(x, y, bw, bh);
    ctx.fill();
    const lineHeight = (h / Math.max(1, item.lines.length)) * scale;
    const inner = { w: bw - pad * scale, h: bh - pad * scale };
    const measureAt = (s, size) => { ctx.font = `600 ${size}px ${FONT}`; return ctx.measureText(s).width; };
    const { size, lines } = fit(item.translation, inner.w, inner.h, measureAt, { maxSize: lineHeight * 0.9, noSpaces });
    ctx.font = `600 ${size}px ${FONT}`;
    ctx.fillStyle = `rgb(${ink})`;
    ctx.textBaseline = 'middle';
    ctx.textAlign = 'left';
    const total = lines.length * size * 1.15;
    let ty = y + (bh - total) / 2 + size * 0.575;
    for (const line of lines) {
      ctx.fillText(line, x + pad * scale / 2, ty, inner.w);
      ty += size * 1.15;
    }
  }
}
