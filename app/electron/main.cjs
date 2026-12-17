// The desktop app (Windows, Mac and Linux): a window that shows web/.
const { app, BrowserWindow, protocol, session, shell, net } = require('electron');
const path = require('node:path');
const { pathToFileURL } = require('node:url');

const WEB = path.join(__dirname, '..', 'web');
const MODEL_HOST = 'https://storage.googleapis.com/*';
const TYPES = {
  '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.json': 'application/json',
  '.wasm': 'application/wasm', '.png': 'image/png', '.svg': 'image/svg+xml',
};

// app:// behaves like a secure website, so workers, WebAssembly and storage all work.
protocol.registerSchemesAsPrivileged([{
  scheme: 'app',
  privileges: { standard: true, secure: true, supportFetchAPI: true, corsEnabled: true, stream: true },
}]);

if (!app.requestSingleInstanceLock()) app.quit();

function serveWeb() {
  protocol.handle('app', async (request) => {
    const { pathname } = new URL(request.url);
    const file = path.normalize(path.join(WEB, decodeURIComponent(pathname)));
    if (!file.startsWith(WEB + path.sep)) return new Response('Not found', { status: 404 });
    const response = await net.fetch(pathToFileURL(file).toString());
    if (!response.ok) return response;
    const type = TYPES[path.extname(file).toLowerCase()] || 'application/octet-stream';
    return new Response(response.body, { headers: { 'content-type': type } });
  });
}

function allowModelDownloads(ses) {
  // Mozilla's model server doesn't send CORS headers; the files are public.
  ses.webRequest.onHeadersReceived({ urls: [MODEL_HOST] }, (details, callback) => {
    const headers = { ...details.responseHeaders };
    for (const k of Object.keys(headers)) if (k.toLowerCase() === 'access-control-allow-origin') delete headers[k];
    headers['Access-Control-Allow-Origin'] = ['*'];
    callback({ responseHeaders: headers });
  });
}

function createWindow() {
  const win = new BrowserWindow({
    width: 1100,
    height: 860,
    minWidth: 380,
    minHeight: 560,
    title: 'Transitionals',
    backgroundColor: '#0f1115',
    autoHideMenuBar: true,
    icon: path.join(__dirname, '..', 'resources', 'icon.png'),
    webPreferences: { preload: path.join(__dirname, 'preload.cjs'), contextIsolation: true, sandbox: true },
  });
  win.webContents.setWindowOpenHandler(({ url }) => {
    if (/^https?:/.test(url)) shell.openExternal(url);
    return { action: 'deny' };
  });
  win.loadURL('app://transitionals/index.html');
  return win;
}

app.whenReady().then(() => {
  serveWeb();
  const ses = session.defaultSession;
  allowModelDownloads(ses);
  ses.setPermissionRequestHandler((_wc, permission, callback) => callback(['media', 'clipboard-read', 'persistent-storage'].includes(permission)));
  ses.setPermissionCheckHandler((_wc, permission) => ['media', 'persistent-storage'].includes(permission));
  createWindow();
  app.on('activate', () => { if (!BrowserWindow.getAllWindows().length) createWindow(); });
});

app.on('second-instance', () => {
  const [win] = BrowserWindow.getAllWindows();
  if (win) { if (win.isMinimized()) win.restore(); win.focus(); }
});

app.on('window-all-closed', () => { if (process.platform !== 'darwin') app.quit(); });
