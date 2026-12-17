import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { readCatalog, route, sourceLanguages, targetLanguages, modelFiles, pickModel, OCR_CODES } from '../web/js/catalog.js';

const json = JSON.parse(readFileSync(new URL('../web/data/models.json', import.meta.url)));

test('desktop gets the larger Japanese model, Android the phone one', () => {
  assert.equal(readCatalog(json, 'desktop').pairs['ja-en'].releaseStatus, 'Release Desktop');
  assert.equal(readCatalog(json, 'android').pairs['ja-en'].releaseStatus, 'Release Android');
});

test('released models win over previews', () => {
  const m = pickModel([{ releaseStatus: null }, { releaseStatus: 'Nightly' }, { releaseStatus: 'Release' }], 'desktop');
  assert.equal(m.releaseStatus, 'Release');
});

test('pairs without English go through English', () => {
  const c = readCatalog(json, 'desktop');
  assert.deepEqual(route(c, 'ja', 'fr').map((s) => `${s.from}-${s.to}`), ['ja-en', 'en-fr']);
  assert.deepEqual(route(c, 'de', 'en').map((s) => `${s.from}-${s.to}`), ['de-en']);
  assert.deepEqual(route(c, 'en', 'en'), []);
  assert.equal(route(c, 'xx', 'en'), null);
});

test('every source language can be read', () => {
  const c = readCatalog(json, 'desktop');
  const src = sourceLanguages(c);
  assert.ok(src.includes('ja') && src.includes('zh') && src.includes('en'));
  for (const l of src) assert.ok(OCR_CODES[l], l);
  assert.ok(targetLanguages(c).includes('es'));
});

test('split vocabularies are passed as two files', () => {
  const c = readCatalog(json, 'desktop');
  assert.equal(modelFiles(c.pairs['en-ja']).vocabs.length, 2);
  assert.equal(modelFiles(c.pairs['de-en']).vocabs.length, 1);
});
