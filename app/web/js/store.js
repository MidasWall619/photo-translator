// Keeps downloaded translation models on the device, so they work offline.
const DB = 'transitionals';
const FILES = 'files';
const META = 'meta';

let dbPromise;
function db() {
  dbPromise ||= new Promise((resolve, reject) => {
    const req = indexedDB.open(DB, 1);
    req.onupgradeneeded = () => {
      req.result.createObjectStore(FILES);
      req.result.createObjectStore(META);
    };
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error);
  });
  return dbPromise;
}

function run(store, mode, fn) {
  return db().then((d) => new Promise((resolve, reject) => {
    const tx = d.transaction(store, mode);
    const req = fn(tx.objectStore(store));
    tx.oncomplete = () => resolve(req && req.result);
    tx.onerror = () => reject(tx.error);
    tx.onabort = () => reject(tx.error || new Error('Storage was refused'));
  }));
}

export const getFile = (key) => run(FILES, 'readonly', (s) => s.get(key));
export const putFile = (key, blob) => run(FILES, 'readwrite', (s) => s.put(blob, key));
export const deleteFile = (key) => run(FILES, 'readwrite', (s) => s.delete(key));
export const fileKeys = () => run(FILES, 'readonly', (s) => s.getAllKeys());
export const getMeta = (key) => run(META, 'readonly', (s) => s.get(key));
export const putMeta = (key, value) => run(META, 'readwrite', (s) => s.put(value, key));

// Asks the browser not to clear downloads when space runs low.
export function keepDownloads() {
  if (navigator.storage && navigator.storage.persist) navigator.storage.persist().catch(() => {});
}

export async function gunzip(blob) {
  const stream = blob.stream().pipeThrough(new DecompressionStream('gzip'));
  return new Response(stream).arrayBuffer();
}
