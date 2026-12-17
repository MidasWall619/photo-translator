import test from 'node:test';
import assert from 'node:assert/strict';
import { paperAndInk, wrap, fit, contrast } from '../web/js/paint.js';

const measure = (s) => s.length * 10; // 10px per character

test('a dark sign with light letters keeps its colours', () => {
  const px = [];
  for (let i = 0; i < 100; i++) px.push(...(i < 80 ? [20, 40, 120, 255] : [250, 250, 250, 255]));
  const { paper, ink } = paperAndInk(new Uint8ClampedArray(px));
  assert.deepEqual(paper, [20, 40, 120]);
  assert.deepEqual(ink, [250, 250, 250]);
});

test('low-contrast ink is replaced with black or white', () => {
  const px = [];
  for (let i = 0; i < 100; i++) px.push(...(i < 80 ? [200, 200, 200, 255] : [180, 180, 180, 255]));
  const { paper, ink } = paperAndInk(new Uint8ClampedArray(px));
  assert.ok(contrast(paper, ink) >= 4.5);
});

test('wraps at spaces, and breaks words that are too long', () => {
  assert.deepEqual(wrap('the exit is on the left', 100, measure), ['the exit', 'is on the', 'left']);
  assert.deepEqual(wrap('abcdefghijkl', 50, measure), ['abcde', 'fghij', 'kl']);
});

test('languages without spaces wrap between characters', () => {
  assert.deepEqual(wrap('出口は左側です', 30, measure, true), ['出口は', '左側で', 'す']);
});

test('fit finds the largest size that fits', () => {
  const at = (s, size) => s.length * size * 0.5;
  const r = fit('hello world', 100, 40, at, { maxSize: 40 });
  assert.ok(r.lines.length * r.size * 1.15 <= 40);
  assert.ok(r.size > 10);
});

import { paragraphs } from '../web/js/ocr.js';
const line = (text, x0, y0, h, w = 400) => ({ text, confidence: 90, bbox: { x0, y0, x1: x0 + w, y1: y0 + h } });

test('a heading stays apart; a sentence over two lines joins', () => {
  const blocks = [{ paragraphs: [
    { lines: [line('Salida de emergencia', 210, 220, 70), line('No obstruir la puerta.', 210, 350, 48)] },
    { lines: [line('Prohibido fumar en todo', 210, 420, 48)] },
    { lines: [line('el edificio.', 210, 480, 48)] },
  ] }];
  const p = paragraphs(blocks, 'es').map((x) => x.text);
  assert.deepEqual(p, ['Salida de emergencia', 'No obstruir la puerta. Prohibido fumar en todo el edificio.']);
});

test('Japanese lines join without spaces', () => {
  const blocks = [{ paragraphs: [{ lines: [line('出口は', 0, 0, 40), line('左側です', 0, 50, 40)] }] }];
  assert.equal(paragraphs(blocks, 'ja')[0].text, '出口は左側です');
});
