import { catalog, translate, prepare, isReady, downloadSize, downloadedPairs, removePair } from './translator.js';
import { read, prepareReading } from './ocr.js';
import { paintTranslations } from './paint.js';
import { sourceLanguages, targetLanguages, languageName, route } from './catalog.js';
import { savePicture, isAndroid } from './platform.js';
import { VERSION } from '../vendor/version.js';

const $ = (id) => document.getElementById(id);
const state = { from: 'es', to: 'en', tab: 'camera', live: true, facing: 'environment', stream: null, busy: false };

// ---------- status bar ----------
let statusTimer;
function status(text, progress = null, { error = false, hideAfter = 0 } = {}) {
  clearTimeout(statusTimer);
  const el = $('status');
  el.hidden = !text;
  el.classList.toggle('error', error);
  $('status-text').textContent = text || '';
  el.querySelector('.meter').hidden = progress === null;
  if (progress !== null) $('status-meter').style.width = `${Math.round(progress * 100)}%`;
  if (hideAfter) statusTimer = setTimeout(() => status(''), hideAfter);
}
const mb = (bytes) => `${Math.max(1, Math.round(bytes / 1e6))} MB`;
const showError = (e) => { console.error(e); status(friendly(e), null, { error: true }); };
function friendly(e) {
  const msg = (e && e.message) || String(e);
  if (/fetch|network|Download failed|Failed to/i.test(msg)) return 'Couldn’t download this language. Connect to the internet once to get it, then it works offline.';
  return msg;
}

// ---------- languages ----------
async function setupLanguages() {
  const cat = await catalog();
  const fill = (select, codes) => {
    select.replaceChildren(...codes.map((c) => new Option(languageName(c), c)));
  };
  fill($('from'), sourceLanguages(cat));
  fill($('to'), targetLanguages(cat));
  const saved = JSON.parse(localStorage.getItem('langs') || 'null');
  const mine = (navigator.language || 'en').split('-')[0];
  state.to = saved?.to || (targetLanguages(cat).includes(mine) ? mine : 'en');
  state.from = saved?.from || (state.to === 'en' ? 'es' : 'en');
  $('from').value = state.from;
  $('to').value = state.to;
  $('from').onchange = () => changeLanguages($('from').value, state.to);
  $('to').onchange = () => changeLanguages(state.from, $('to').value);
  $('swap').onclick = () => {
    const ok = [...$('from').options].some((o) => o.value === state.to) && [...$('to').options].some((o) => o.value === state.from);
    if (ok) changeLanguages(state.to, state.from);
    else status(`${languageName(state.to)} can only be translated into, not from.`, null, { hideAfter: 4000 });
  };
}

function changeLanguages(from, to) {
  state.from = from; state.to = to;
  $('from').value = from; $('to').value = to;
  localStorage.setItem('langs', JSON.stringify({ from, to }));
  if (state.tab === 'camera') clearOverlay();
  ensureLanguages().catch(showError);
}

// Downloads what the current pair needs, showing progress.
let ensuring = null;
async function ensureLanguages() {
  const { from, to } = state;
  const key = `${from}-${to}`;
  if (ensuring && ensuring.key === key) return ensuring.promise;
  const promise = (async () => {
    const cat = await catalog();
    if (!route(cat, from, to)) throw new Error(`No translator from ${languageName(from)} to ${languageName(to)} yet.`);
    const names = `${languageName(from)} → ${languageName(to)}`;
    if (!(await isReady(from, to))) {
      const size = await downloadSize(from, to);
      status(`Downloading ${names} (${mb(size)}), once…`, 0);
      await prepare(from, to, (p) => status(`Downloading ${names} (${mb(size)}), once…`, p * 0.9));
    }
    status(`Getting ${languageName(from)} reading ready…`, 0.9);
    await prepareReading(from, (p) => status(`Downloading ${languageName(from)} reading data, once…`, 0.9 + p * 0.1));
    status('');
    refreshDownloads();
  })();
  ensuring = { key, promise };
  promise.finally(() => { if (ensuring?.promise === promise) ensuring = null; });
  return promise;
}

// ---------- the pipeline ----------
async function readAndTranslate(canvas) {
  const items = await read(canvas, state.from);
  if (!items.length) return [];
  const out = await translate(items.map((i) => i.text), state.from, state.to);
  items.forEach((item, i) => { item.translation = out[i]; });
  return items;
}

// ---------- camera ----------
const frame = document.createElement('canvas');

async function startCamera() {
  if (state.stream) return;
  const msg = $('camera-message');
  msg.hidden = false;
  msg.textContent = 'Starting the camera…';
  try {
    state.stream = await navigator.mediaDevices.getUserMedia({
      video: { facingMode: state.facing, width: { ideal: 1920 }, height: { ideal: 1080 } }, audio: false,
    });
    const video = $('video');
    video.srcObject = state.stream;
    await video.play();
    msg.hidden = true;
    const cams = (await navigator.mediaDevices.enumerateDevices()).filter((d) => d.kind === 'videoinput');
    $('flip').hidden = cams.length < 2;
    liveLoop();
  } catch (e) {
    console.warn(e);
    msg.textContent = 'No camera is available. You can still use Photo.';
    state.stream = null;
  }
}

function stopCamera() {
  if (!state.stream) return;
  state.stream.getTracks().forEach((t) => t.stop());
  state.stream = null;
  $('video').srcObject = null;
}

function grab(maxSide) {
  const video = $('video');
  const vw = video.videoWidth, vh = video.videoHeight;
  if (!vw || !vh) return null;
  const s = Math.min(1, maxSide / Math.max(vw, vh));
  frame.width = Math.round(vw * s);
  frame.height = Math.round(vh * s);
  frame.getContext('2d', { willReadFrequently: true }).drawImage(video, 0, 0, frame.width, frame.height);
  return frame;
}

function clearOverlay() {
  const o = $('overlay');
  o.getContext('2d').clearRect(0, 0, o.width, o.height);
}

let looping = false;
async function liveLoop() {
  if (looping) return;
  looping = true;
  try {
    while (state.stream && state.tab === 'camera') {
      if (!state.live || state.busy) { await sleep(300); continue; }
      try {
        await ensureLanguages();
        const f = grab(1280);
        if (!f) { await sleep(200); continue; }
        const items = await readAndTranslate(f);
        if (!state.live || state.tab !== 'camera') continue;
        const o = $('overlay');
        o.width = f.width; o.height = f.height;
        const ctx = o.getContext('2d');
        ctx.clearRect(0, 0, o.width, o.height);
        paintTranslations(ctx, f, items, state.to);
      } catch (e) {
        showError(e);
        await sleep(3000);
      }
      await sleep(150);
    }
  } finally {
    looping = false;
  }
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// ---------- photo ----------
const original = document.createElement('canvas');
let painted = null;
let lastItems = [];

async function translatePicture(source) {
  state.busy = true;
  showTab('photo');
  $('photo-empty').hidden = true;
  $('save').disabled = true;
  $('lines').replaceChildren();
  const view = $('photo');
  view.width = source.width; view.height = source.height;
  view.getContext('2d').drawImage(source, 0, 0);
  original.width = source.width; original.height = source.height;
  original.getContext('2d', { willReadFrequently: true }).drawImage(source, 0, 0);
  try {
    await ensureLanguages();
    status('Reading the picture…', null);
    const items = await readAndTranslate(original);
    lastItems = items;
    painted = document.createElement('canvas');
    painted.width = original.width; painted.height = original.height;
    const pctx = painted.getContext('2d');
    pctx.drawImage(original, 0, 0);
    paintTranslations(pctx, original, items, state.to);
    view.getContext('2d').drawImage(painted, 0, 0);
    showLines(items);
    $('save').disabled = false;
    $('hold-hint').hidden = !items.length;
    status(items.length ? '' : `No ${languageName(state.from)} text found. Try closer, or check the “from” language.`, null, { hideAfter: items.length ? 0 : 6000 });
  } catch (e) {
    showError(e);
  } finally {
    state.busy = false;
  }
}

function showLines(items) {
  $('lines').replaceChildren(...items.map((i) => {
    const li = document.createElement('li');
    const src = document.createElement('div'); src.className = 'src'; src.textContent = i.text;
    const dst = document.createElement('div'); dst.className = 'dst'; dst.textContent = i.translation;
    li.append(dst, src);
    return li;
  }));
}

async function loadImageFile(file) {
  if (!file || !file.type.startsWith('image/')) return;
  const bitmap = await createImageBitmap(file, { imageOrientation: 'from-image' }).catch(() => null);
  if (!bitmap) { status('That picture couldn’t be opened.', null, { error: true }); return; }
  const max = 2400;
  const s = Math.min(1, max / Math.max(bitmap.width, bitmap.height));
  const c = document.createElement('canvas');
  c.width = Math.round(bitmap.width * s); c.height = Math.round(bitmap.height * s);
  c.getContext('2d').drawImage(bitmap, 0, 0, c.width, c.height);
  translatePicture(c);
}

function setupPhoto() {
  for (const id of ['pick', 'snap']) {
    $(id).onchange = (e) => { loadImageFile(e.target.files[0]); e.target.value = ''; };
  }
  const view = $('photo');
  const show = (c) => { if (c) view.getContext('2d').drawImage(c, 0, 0); };
  view.addEventListener('pointerdown', () => painted && show(original));
  for (const ev of ['pointerup', 'pointerleave', 'pointercancel']) view.addEventListener(ev, () => painted && show(painted));
  view.addEventListener('contextmenu', (e) => e.preventDefault());

  $('save').onclick = async () => {
    if (!painted) return;
    try {
      await savePicture(painted, `Transitionals-${new Date().toISOString().slice(0, 19).replace(/[:T]/g, '-')}.jpg`);
    } catch (e) { showError(e); }
  };

  const viewer = $('photo-viewer');
  viewer.addEventListener('dragover', (e) => { e.preventDefault(); viewer.classList.add('dragging'); });
  viewer.addEventListener('dragleave', () => viewer.classList.remove('dragging'));
  viewer.addEventListener('drop', (e) => { e.preventDefault(); viewer.classList.remove('dragging'); loadImageFile(e.dataTransfer.files[0]); });
  document.addEventListener('paste', (e) => {
    if (state.tab === 'type') return;
    const item = [...(e.clipboardData?.items || [])].find((i) => i.type.startsWith('image/'));
    if (item) loadImageFile(item.getAsFile());
  });
}

// ---------- camera buttons ----------
function setupCamera() {
  $('live').onclick = () => {
    state.live = !state.live;
    $('live').textContent = `Live: ${state.live ? 'on' : 'off'}`;
    $('live').setAttribute('aria-pressed', String(state.live));
    if (!state.live) clearOverlay();
  };
  $('capture').onclick = () => {
    const video = $('video');
    if (!video.videoWidth) return;
    const c = document.createElement('canvas');
    const s = Math.min(1, 2400 / Math.max(video.videoWidth, video.videoHeight));
    c.width = Math.round(video.videoWidth * s); c.height = Math.round(video.videoHeight * s);
    c.getContext('2d').drawImage(video, 0, 0, c.width, c.height);
    translatePicture(c);
  };
  $('flip').onclick = () => {
    state.facing = state.facing === 'environment' ? 'user' : 'environment';
    stopCamera();
    startCamera();
  };
}

// ---------- typing ----------
function setupType() {
  $('type-go').onclick = async () => {
    const text = $('type-in').value.trim();
    if (!text) return;
    $('type-go').disabled = true;
    try {
      await ensureLanguages();
      const parts = text.split(/\n/);
      const keep = parts.map((p) => p.trim()).filter(Boolean);
      const out = await translate(keep, state.from, state.to);
      let k = 0;
      $('type-out').textContent = parts.map((p) => (p.trim() ? out[k++] : '')).join('\n');
    } catch (e) {
      showError(e);
    } finally {
      $('type-go').disabled = false;
    }
  };
  $('type-in').addEventListener('keydown', (e) => { if (e.key === 'Enter' && (e.metaKey || e.ctrlKey)) $('type-go').click(); });
}

// ---------- downloads ----------
async function refreshDownloads() {
  const list = await downloadedPairs();
  const ul = $('downloads');
  if (!list.length) { ul.replaceChildren(Object.assign(document.createElement('li'), { textContent: 'Nothing yet.' })); return; }
  ul.replaceChildren(...list.map(({ pair, size }) => {
    const [a, b] = pair.split('-');
    const li = document.createElement('li');
    const label = document.createElement('span');
    label.textContent = `${languageName(a)} → ${languageName(b)} · ${mb(size)}`;
    const rm = document.createElement('button');
    rm.className = 'danger'; rm.textContent = 'Remove';
    rm.onclick = async () => { await removePair(pair); refreshDownloads(); };
    li.append(label, rm);
    return li;
  }));
}

// ---------- tabs ----------
function showTab(name) {
  state.tab = name;
  for (const b of document.querySelectorAll('.tabs button')) b.classList.toggle('active', b.dataset.tab === name);
  for (const s of document.querySelectorAll('.tab')) s.hidden = s.id !== `tab-${name}`;
  if (name === 'camera') startCamera(); else stopCamera();
  if (name === 'languages') refreshDownloads();
}

async function main() {
  $('about').textContent = `Transitionals ${VERSION}. Reading by Tesseract. Translation by Mozilla’s Firefox Translations models. Everything runs on this device.`;
  for (const b of document.querySelectorAll('.tabs button')) b.onclick = () => showTab(b.dataset.tab);
  setupCamera(); setupPhoto(); setupType();
  try {
    await setupLanguages();
  } catch (e) { showError(e); }
  // Phones open on the camera; computers usually have a picture to drop in.
  showTab(isAndroid || matchMedia('(pointer: coarse)').matches ? 'camera' : 'photo');
  ensureLanguages().catch(showError);
}

main();
