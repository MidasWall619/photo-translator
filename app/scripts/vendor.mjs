// Copies the reading and translation engines from node_modules into web/vendor,
// so the app has everything it needs with no connection.
import { cpSync, mkdirSync, readdirSync, rmSync, writeFileSync, readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const nm = join(root, 'node_modules');
const out = join(root, 'web', 'vendor');
rmSync(out, { recursive: true, force: true });

const copy = (from, to) => { mkdirSync(dirname(join(out, to)), { recursive: true }); cpSync(join(nm, from), join(out, to)); };

for (const f of ['bergamot-translator-worker.js', 'bergamot-translator-worker.wasm']) {
  copy(`@browsermt/bergamot-translator/worker/${f}`, `bergamot/${f}`);
}
for (const f of ['tesseract.esm.min.js', 'worker.min.js']) copy(`tesseract.js/dist/${f}`, `tesseract/${f}`);
for (const f of readdirSync(join(nm, 'tesseract.js-core')).filter((f) => f.endsWith('.wasm.js'))) {
  copy(`tesseract.js-core/${f}`, `tesseract/core/${f}`);
}

const { version } = JSON.parse(readFileSync(join(root, 'package.json')));
writeFileSync(join(out, 'version.js'), `export const VERSION = ${JSON.stringify(version)};\n`);
console.log('vendor ready:', out);
