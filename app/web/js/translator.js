// Translation: downloads each language once, then translates offline.
import { MODELS_URL, readCatalog, route, modelFiles, modelSize } from './catalog.js';
import { download, platform } from './platform.js';
import { getFile, putFile, deleteFile, fileKeys, getMeta, putMeta, gunzip, keepDownloads } from './store.js';

let worker;
let nextId = 1;
const pending = new Map();
let queue = Promise.resolve();

function call(name, ...args) {
  worker ||= startWorker();
  return new Promise((resolve, reject) => {
    const id = nextId++;
    pending.set(id, { resolve, reject });
    worker.postMessage({ id, name, args }, transferables(args));
  });
}

function startWorker() {
  const w = new Worker(new URL('./translate-worker.js', import.meta.url));
  w.onmessage = ({ data: { id, result, error } }) => {
    const p = pending.get(id);
    pending.delete(id);
    if (error) p.reject(new Error(error)); else p.resolve(result);
  };
  return w;
}

function transferables(args) {
  const out = [];
  for (const a of args) {
    if (a && typeof a === 'object' && a.model instanceof ArrayBuffer) out.push(a.model, a.shortlist, ...a.vocabs);
  }
  return out;
}

// The model list: the newest from Mozilla when online, otherwise the last one seen.
let catalogPromise;
export function catalog() {
  catalogPromise ||= (async () => {
    let json = await getMeta('models.json').catch(() => null);
    if (!json) json = await (await fetch(new URL('../data/models.json', import.meta.url))).json();
    refreshCatalog();
    return readCatalog(json, platform);
  })();
  return catalogPromise;
}

async function refreshCatalog() {
  try {
    const blob = await download(MODELS_URL);
    const json = JSON.parse(await blob.text());
    if (json && json.models) await putMeta('models.json', json);
  } catch { /* offline: keep the copy we have */ }
}

function pairKey(step) {
  return `${step.from}-${step.to}`;
}

function filesOf(step) {
  const f = modelFiles(step.model);
  return [f.model, f.shortlist, ...f.vocabs];
}

// Is everything needed for this pair already on the device?
export async function isReady(from, to) {
  const steps = route(await catalog(), from, to);
  if (!steps) return false;
  const have = new Set(await fileKeys());
  return steps.every((s) => filesOf(s).every((f) => have.has(f)));
}

export async function downloadSize(from, to) {
  const steps = route(await catalog(), from, to) || [];
  const have = new Set(await fileKeys());
  return steps.filter((s) => !filesOf(s).every((f) => have.has(f))).reduce((n, s) => n + modelSize(s.model), 0);
}

// Downloads anything missing for this pair. onProgress gets 0..1.
export async function prepare(from, to, onProgress = () => {}) {
  const cat = await catalog();
  const steps = route(cat, from, to);
  if (!steps) throw new Error('No translator for this pair yet');
  const have = new Set(await fileKeys());
  const missing = steps.flatMap(filesOf).filter((f) => !have.has(f));
  for (let i = 0; i < missing.length; i++) {
    const blob = await download(`${cat.baseUrl}/${missing[i]}`, (p) => onProgress((i + p) / missing.length));
    await putFile(missing[i], blob);
  }
  if (missing.length) keepDownloads();
  onProgress(1);
  return steps;
}

async function load(step) {
  const key = pairKey(step);
  if (await call('has', key)) return key;
  const f = modelFiles(step.model);
  const read = async (path) => {
    const blob = await getFile(path);
    if (!blob) throw new Error('A language download is missing');
    return gunzip(blob);
  };
  const files = {
    model: await read(f.model),
    shortlist: await read(f.shortlist),
    vocabs: await Promise.all(f.vocabs.map(read)),
  };
  await call('load', key, files);
  return key;
}

// Translates a list of texts. Same-language requests come back unchanged.
export function translate(texts, from, to, onProgress) {
  const job = queue.then(async () => {
    if (from === to || !texts.length) return texts.slice();
    const steps = await prepare(from, to, onProgress);
    await call('initialize');
    const keys = [];
    for (const s of steps) keys.push(await load(s));
    return call('translate', keys, texts);
  });
  queue = job.catch(() => {});
  return job;
}

// Languages with something downloaded, and removing them.
export async function downloadedPairs() {
  const cat = await catalog();
  const have = new Set(await fileKeys());
  return Object.entries(cat.pairs)
    .filter(([, m]) => { const f = modelFiles(m); return [f.model, f.shortlist, ...f.vocabs].every((p) => have.has(p)); })
    .map(([pair, m]) => ({ pair, size: modelSize(m) }));
}

export async function removePair(pair) {
  const cat = await catalog();
  const m = cat.pairs[pair];
  if (!m) return;
  const f = modelFiles(m);
  if (worker) await call('unload', pair);
  for (const p of [f.model, f.shortlist, ...f.vocabs]) await deleteFile(p);
}
