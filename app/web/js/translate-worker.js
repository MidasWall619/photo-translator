// Runs Mozilla's Bergamot translator (WebAssembly) off the main thread.
// Adapted from @browsermt/bergamot-translator's worker (MPL-2.0).
/* global importScripts */
var Module = {};
let models = new Map();
let service = null;

const GEMM = {
  int8_prepare_a: 'int8PrepareAFallback',
  int8_prepare_b: 'int8PrepareBFallback',
  int8_prepare_b_from_transposed: 'int8PrepareBFromTransposedFallback',
  int8_prepare_b_from_quantized_transposed: 'int8PrepareBFromQuantizedTransposedFallback',
  int8_prepare_bias: 'int8PrepareBiasFallback',
  int8_multiply_and_add_bias: 'int8MultiplyAndAddBiasFallback',
  int8_select_columns_of_b: 'int8SelectColumnsOfBFallback',
};

const CONFIG = `beam-size: 1
normalize: 1.0
word-penalty: 0
cpu-threads: 0
gemm-precision: int8shiftAlphaAll
skip-cost: true
alignment: soft
quiet: true
quiet-translation: true
max-length-break: 128
mini-batch-words: 1024
workspace: 128
max-length-factor: 2.0
`;

const api = {
  async initialize() {
    if (service) return;
    const base = new URL('../vendor/bergamot/', self.location);
    const wasm = await (await fetch(new URL('bergamot-translator-worker.wasm', base))).arrayBuffer();
    await new Promise((resolve, reject) => {
      Object.assign(Module, {
        instantiateWasm(info, accept) {
          const gemm = Object.fromEntries(Object.entries(GEMM).map(([k, name]) => [k, (...a) => Module.asm[name](...a)]));
          WebAssembly.instantiate(wasm, { ...info, wasm_gemm: gemm })
            .then(({ instance }) => accept(instance)).catch(reject);
          return {};
        },
        onRuntimeInitialized: resolve,
      });
      self.Module = Module;
      importScripts(new URL('bergamot-translator-worker.js', base).href);
    });
    service = new Module.BlockingService({ cacheSize: 0 });
  },

  has(key) {
    return models.has(key);
  },

  load(key, { model, shortlist, vocabs }) {
    if (models.has(key)) return;
    const aligned = (buffer, align) => {
      const bytes = new Int8Array(buffer);
      const mem = new Module.AlignedMemory(bytes.byteLength, align);
      mem.getByteArrayView().set(bytes);
      return mem;
    };
    const vocabList = new Module.AlignedMemoryList();
    vocabs.forEach((v) => vocabList.push_back(aligned(v, 64)));
    models.set(key, new Module.TranslationModel(CONFIG, aligned(model, 256), aligned(shortlist, 64), vocabList, null));
  },

  unload(key) {
    const m = models.get(key);
    if (m) { m.delete(); models.delete(key); }
  },

  translate(keys, texts) {
    const input = new Module.VectorString();
    const options = new Module.VectorResponseOptions();
    texts.forEach((t) => { input.push_back(t); options.push_back({ alignment: false, html: false, qualityScores: false }); });
    const chain = keys.map((k) => models.get(k));
    if (chain.some((m) => !m)) throw new Error('A language is not loaded');
    const responses = chain.length > 1
      ? service.translateViaPivoting(chain[0], chain[1], input, options)
      : service.translate(chain[0], input, options);
    const out = texts.map((_, i) => responses.get(i).getTranslatedText());
    input.delete(); options.delete(); responses.delete();
    return out;
  },
};

self.onmessage = async ({ data: { id, name, args } }) => {
  try {
    const result = await api[name](...args);
    self.postMessage({ id, result });
  } catch (e) {
    self.postMessage({ id, error: e && e.message ? e.message : String(e) });
  }
};
