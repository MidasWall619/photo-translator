// Which translation models and reading (OCR) data each language needs.
// Pure functions, so they can be tested in Node.

// Translation models come from Mozilla's Firefox Translations project.
// Every model goes to or from English, so other pairs go through English.
export const MODELS_URL =
  'https://storage.googleapis.com/moz-fx-translations-data--303e-prod-translations-data/db/models.json';

// Reading data: Tesseract's fast models, which suit a phone.
export const TESSDATA_URL = 'https://raw.githubusercontent.com/tesseract-ocr/tessdata_fast/main';

// Tesseract language codes for each translation language. Some scripts need two.
export const OCR_CODES = {
  af: ['afr'], ar: ['ara'], az: ['aze'], be: ['bel'], bg: ['bul'], bn: ['ben'], bs: ['bos'],
  ca: ['cat'], cs: ['ces'], da: ['dan'], de: ['deu'], el: ['ell'], en: ['eng'], es: ['spa'],
  et: ['est'], eu: ['eus'], fa: ['fas'], fi: ['fin'], fr: ['fra'], gl: ['glg'], gu: ['guj'],
  hbs: ['hrv', 'srp_latn'], he: ['heb'], hi: ['hin'], hr: ['hrv'], hu: ['hun'], id: ['ind'],
  is: ['isl'], it: ['ita'], ja: ['jpn', 'jpn_vert'], kn: ['kan'], ko: ['kor'], lt: ['lit'],
  lv: ['lav'], ml: ['mal'], mr: ['mar'], ms: ['msa'], nb: ['nor'], nl: ['nld'], nn: ['nor'],
  no: ['nor'], pl: ['pol'], pt: ['por'], ro: ['ron'], ru: ['rus'], sk: ['slk'], sl: ['slv'],
  sq: ['sqi'], sr: ['srp', 'srp_latn'], sv: ['swe'], ta: ['tam'], te: ['tel'], th: ['tha'],
  tl: ['tgl'], tr: ['tur'], ug: ['uig'], uk: ['ukr'], ur: ['urd'], vi: ['vie'],
  zh: ['chi_sim', 'chi_sim_vert'], zh_hant: ['chi_tra', 'chi_tra_vert'],
};

// Languages written without spaces between words.
const NO_SPACES = new Set(['ja', 'zh', 'zh_hant', 'th']);
export const writtenWithoutSpaces = (lang) => NO_SPACES.has(lang);

const NAME_OVERRIDES = { hbs: 'Serbo-Croatian', zh: 'Chinese (Simplified)', zh_hant: 'Chinese (Traditional)', no: 'Norwegian' };

export function languageName(code, locale = 'en') {
  if (NAME_OVERRIDES[code]) return NAME_OVERRIDES[code];
  try {
    const name = new Intl.DisplayNames([locale], { type: 'language' }).of(code.replace('_', '-'));
    if (name && name !== code) return name;
  } catch { /* unknown code */ }
  return code;
}

// Best model for a pair: a released model first (the phone build on Android,
// the larger desktop build elsewhere), then a preview, then anything.
export function pickModel(candidates, platform) {
  if (!candidates || !candidates.length) return null;
  const preferred = platform === 'android' ? 'Release Android' : 'Release Desktop';
  const rank = (m) => {
    const s = m.releaseStatus || '';
    if (s === preferred) return 0;
    if (s === 'Release') return 1;
    if (s.startsWith('Release')) return 2;
    if (s) return 3;
    return 4;
  };
  return [...candidates].sort((a, b) => rank(a) - rank(b))[0];
}

// Turns models.json into { baseUrl, pairs: { 'de-en': model } }.
export function readCatalog(json, platform) {
  const pairs = {};
  for (const [pair, candidates] of Object.entries(json.models || {})) {
    const model = pickModel(candidates, platform);
    if (model) pairs[pair] = model;
  }
  return { baseUrl: json.baseUrl, pairs };
}

// Every language that can be translated from (has a model into English, or is English).
export function sourceLanguages(catalog) {
  const langs = new Set(['en']);
  for (const pair of Object.keys(catalog.pairs)) {
    const [from, to] = pair.split('-');
    if (to === 'en' && OCR_CODES[from]) langs.add(from);
  }
  return sortByName([...langs]);
}

export function targetLanguages(catalog) {
  const langs = new Set(['en']);
  for (const pair of Object.keys(catalog.pairs)) {
    const [from, to] = pair.split('-');
    if (from === 'en') langs.add(to);
  }
  return sortByName([...langs]);
}

function sortByName(codes) {
  return codes.sort((a, b) => languageName(a).localeCompare(languageName(b)));
}

// The models to run, in order, to go from one language to another.
export function route(catalog, from, to) {
  if (from === to) return [];
  if (from === 'en' || to === 'en') {
    const m = catalog.pairs[`${from}-${to}`];
    return m ? [{ from, to, model: m }] : null;
  }
  const a = catalog.pairs[`${from}-en`];
  const b = catalog.pairs[`en-${to}`];
  return a && b ? [{ from, to: 'en', model: a }, { from: 'en', to, model: b }] : null;
}

// The files one model needs, in the order the translator wants them.
export function modelFiles(model) {
  const f = model.files;
  const vocabs = f.vocab ? [f.vocab.path] : [f.srcVocab.path, f.trgVocab.path];
  return { model: f.model.path, shortlist: f.lexicalShortlist.path, vocabs };
}

export function modelSize(model) {
  return model.files.model.uncompressedSize || 0;
}
