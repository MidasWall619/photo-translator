// Where the app is running, and the few things that differ between platforms.
const cap = globalThis.Capacitor;

export const isAndroid = !!(cap && cap.getPlatform && cap.getPlatform() === 'android');
export const isDesktop = !!globalThis.transitionalsDesktop;
export const platform = isAndroid ? 'android' : 'desktop';

function plugin(name) {
  return cap && cap.registerPlugin ? cap.registerPlugin(name) : null;
}

// Downloads a file and returns it as a Blob, reporting progress as a 0..1 fraction.
// Android downloads natively, because the model server doesn't allow web pages to read it.
// The desktop app lets the page read it (see electron/main.cjs).
export async function download(url, onProgress = () => {}) {
  if (isAndroid) return downloadNative(url, onProgress);
  const response = await fetch(url, { credentials: 'omit' });
  if (!response.ok) throw new Error(`Download failed (${response.status})`);
  const total = Number(response.headers.get('content-length')) || 0;
  const reader = response.body.getReader();
  const chunks = [];
  let received = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    chunks.push(value);
    received += value.length;
    if (total) onProgress(received / total);
  }
  onProgress(1);
  return new Blob(chunks);
}

async function downloadNative(url, onProgress) {
  const Filesystem = plugin('Filesystem');
  const FileTransfer = plugin('FileTransfer');
  const path = `downloads/${Date.now()}-${Math.random().toString(36).slice(2)}`;
  const { uri } = await Filesystem.getUri({ directory: 'CACHE', path });
  await Filesystem.mkdir({ directory: 'CACHE', path: 'downloads', recursive: true }).catch(() => {});
  const listener = await FileTransfer.addListener('progress', (p) => {
    if (p.url === url && p.lengthComputable && p.contentLength) onProgress(p.bytes / p.contentLength);
  });
  try {
    await FileTransfer.downloadFile({ url, path: uri, progress: true });
    const response = await fetch(cap.convertFileSrc(uri));
    const blob = await response.blob();
    onProgress(1);
    return blob;
  } finally {
    listener.remove();
    Filesystem.deleteFile({ directory: 'CACHE', path }).catch(() => {});
  }
}

// Saves or shares a finished picture.
export async function savePicture(canvas, name) {
  const blob = await new Promise((resolve) => canvas.toBlob(resolve, 'image/jpeg', 0.92));
  if (isAndroid) {
    const Filesystem = plugin('Filesystem');
    const Share = plugin('Share');
    const data = await blobToBase64(blob);
    const { uri } = await Filesystem.writeFile({ directory: 'CACHE', path: name, data });
    await Share.share({ title: 'Transitionals', files: [uri] });
    return 'shared';
  }
  const a = document.createElement('a');
  a.href = URL.createObjectURL(blob);
  a.download = name;
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 10000);
  return 'saved';
}

function blobToBase64(blob) {
  return new Promise((resolve, reject) => {
    const r = new FileReader();
    r.onload = () => resolve(String(r.result).split(',')[1]);
    r.onerror = reject;
    r.readAsDataURL(blob);
  });
}
