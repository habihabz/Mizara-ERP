// Mizara ERP desktop app.
// It does NOT contain its own copy of the screens: it opens the deployed Angular app
// (https://erp.mizarafancy.com), so every change made in mizara-erp.client and deployed with
// deploy/publish.ps1 shows up here too, with no reinstall. Only desktop-specific behaviour lives here.
const { app, BrowserWindow, Menu, shell, dialog, session, ipcMain } = require('electron');
const qbizo = require('./qbizo');
const path = require('path');
const fs = require('fs');

const DEFAULT_URL = 'https://erp.mizarafancy.com';

// Server address: --url=... on the command line, then MIZARA_URL, then config.json in the
// user-data folder ({ "url": "https://..." }), then the production server.
function resolveAppUrl() {
  const arg = process.argv.find(a => a.startsWith('--url='));
  if (arg) return arg.slice('--url='.length);
  if (process.env.MIZARA_URL) return process.env.MIZARA_URL;
  try {
    const cfg = JSON.parse(fs.readFileSync(path.join(app.getPath('userData'), 'config.json'), 'utf8'));
    if (cfg.url) return cfg.url;
  } catch { /* no config file: use the default */ }
  return DEFAULT_URL;
}

const APP_URL = resolveAppUrl().replace(/\/+$/, '');
const APP_ORIGIN = new URL(APP_URL).origin;
const isLocalDev = /^https:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(APP_ORIGIN);
const isAppUrl = (url) => { try { return new URL(url).origin === APP_ORIGIN; } catch { return false; } };

// ---- window size / position remembered between runs ----
const stateFile = () => path.join(app.getPath('userData'), 'window-state.json');
function loadWindowState() {
  try { return JSON.parse(fs.readFileSync(stateFile(), 'utf8')); } catch { return { width: 1366, height: 820, maximized: true }; }
}
function saveWindowState(win) {
  try {
    const b = win.getNormalBounds();
    fs.writeFileSync(stateFile(), JSON.stringify({ ...b, maximized: win.isMaximized() }));
  } catch { /* not critical */ }
}

let mainWindow;
let settingsWindow;

// ---- Offline ERP (Qbizo) ----
// The ERP page asks for named reports; only pages from the ERP origin are answered (see qbizo.js for the rules).
const fromErp = (e) => { try { return isAppUrl(e.senderFrame?.url || e.sender.getURL()); } catch { return false; } };
const fromSettings = (e) => settingsWindow && !settingsWindow.isDestroyed() && e.sender === settingsWindow.webContents;

function openQbizoSettings() {
  if (settingsWindow && !settingsWindow.isDestroyed()) { settingsWindow.focus(); return; }
  settingsWindow = new BrowserWindow({
    width: 520, height: 640, resizable: false, minimizable: false, maximizable: false,
    parent: mainWindow, modal: !!mainWindow, title: 'Offline ERP (Qbizo) connection', autoHideMenuBar: true,
    icon: path.join(__dirname, '..', 'build', 'icon.png'), backgroundColor: '#f7f5ef',
    webPreferences: { preload: path.join(__dirname, 'qbizo-settings-preload.js'), contextIsolation: true, nodeIntegration: false, sandbox: true },
  });
  settingsWindow.webContents.on('will-navigate', e => e.preventDefault());
  settingsWindow.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
  settingsWindow.loadFile(path.join(__dirname, 'qbizo-settings.html'));
  settingsWindow.on('closed', () => { settingsWindow = null; mainWindow?.webContents.send('qbizo:changed'); });
}

function registerQbizoIpc() {
  ipcMain.handle('qbizo:status', (e) => fromErp(e) ? qbizo.status() : null);
  ipcMain.handle('qbizo:report', (e, name, params) => fromErp(e)
    ? qbizo.runReport(String(name || ''), params && typeof params === 'object' ? params : {})
    : { ok: false, code: 'DENIED', message: 'Not allowed' });
  ipcMain.handle('qbizo:openSettings', (e) => { if (fromErp(e)) openQbizoSettings(); });
  ipcMain.handle('qbizo:settings:get', (e) => fromSettings(e) ? qbizo.status() : null);
  ipcMain.handle('qbizo:settings:test', async (e, c) => {
    if (!fromSettings(e)) return { ok: false, message: 'Not allowed' };
    try { return { ok: true, info: await qbizo.testConnection(c || {}) }; } catch (err) { return { ok: false, message: err.message }; }
  });
  ipcMain.handle('qbizo:settings:save', async (e, c) => {
    if (!fromSettings(e)) return { ok: false, message: 'Not allowed' };
    try { const info = await qbizo.testConnection(c || {}); await qbizo.saveConfig(c || {}); return { ok: true, info }; }
    catch (err) { return { ok: false, message: err.message }; }
  });
  ipcMain.handle('qbizo:settings:close', (e) => { if (fromSettings(e)) settingsWindow.close(); });
}

function createWindow() {
  const state = loadWindowState();
  mainWindow = new BrowserWindow({
    x: state.x, y: state.y, width: state.width, height: state.height,
    minWidth: 1024, minHeight: 640,
    title: 'Mizara ERP',
    icon: path.join(__dirname, '..', 'build', 'icon.png'),
    backgroundColor: '#043325',
    autoHideMenuBar: true,          // the ERP has its own navigation; Alt shows the menu
    show: false,
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: true,
      spellcheck: false,
    },
  });
  const smokeTest = process.env.MIZARA_SMOKE === '1';
  if (smokeTest) {
    // MIZARA_SMOKE=1: stay hidden, print the first real page that loads, quit (verifies a build without a GUI).
    mainWindow.webContents.on('did-finish-load', async () => {
      const url = mainWindow.webContents.getURL();
      if (url.startsWith('chrome-error:')) return;      // the failed load; the offline page follows
      const desktopFlag = await mainWindow.webContents.executeJavaScript('JSON.stringify(window.mizaraDesktop)');
      console.log(`SMOKE url=${url.split('?')[0]} title=${mainWindow.webContents.getTitle()} bridge=${desktopFlag}`);
      app.exit(0);
    });
  } else {
    if (state.maximized) mainWindow.maximize();
    mainWindow.once('ready-to-show', () => mainWindow.show());
  }
  mainWindow.on('close', () => saveWindowState(mainWindow));

  // Lets the web app tell it is running inside the desktop app, if ever needed.
  mainWindow.webContents.setUserAgent(`${mainWindow.webContents.getUserAgent()} MizaraDesktop/${app.getVersion()}`);

  // Stay on the ERP; any other site opens in the normal browser.
  mainWindow.webContents.on('will-navigate', (e, url) => {
    if (!isAppUrl(url)) { e.preventDefault(); shell.openExternal(url); }
  });
  mainWindow.webContents.setWindowOpenHandler(({ url }) => {
    if (isAppUrl(url) || url === 'about:blank') {
      // ERP pop-ups (bill copies, print previews) open as child windows
      return { action: 'allow', overrideBrowserWindowOptions: { autoHideMenuBar: true, parent: mainWindow } };
    }
    if (/^https?:|^mailto:/.test(url)) shell.openExternal(url);
    return { action: 'deny' };
  });

  // No connection / server down -> friendly offline page with a Retry button.
  mainWindow.webContents.on('did-fail-load', (_e, code, desc, url, isMainFrame) => {
    if (!isMainFrame || code === -3) return;          // -3 = aborted (normal during redirects)
    mainWindow.loadFile(path.join(__dirname, 'offline.html'), { query: { target: APP_URL, reason: desc } });
  });

  mainWindow.loadURL(APP_URL);
}

function buildMenu() {
  const template = [
    {
      label: 'File',
      submenu: [
        { label: 'Home', accelerator: 'Alt+Home', click: () => mainWindow?.loadURL(APP_URL) },
        { label: 'Print…', accelerator: 'CmdOrCtrl+P', click: () => mainWindow?.webContents.print() },
        { type: 'separator' },
        { label: 'Offline ERP (Qbizo) connection…', click: () => openQbizoSettings() },
        { type: 'separator' },
        { role: 'quit' },
      ],
    },
    { role: 'editMenu' },
    {
      label: 'View',
      submenu: [
        { role: 'reload' },
        { role: 'forceReload', accelerator: 'F5' },
        { type: 'separator' },
        { role: 'resetZoom' }, { role: 'zoomIn' }, { role: 'zoomOut' },
        { type: 'separator' },
        { role: 'togglefullscreen' },
        { role: 'toggleDevTools' },
      ],
    },
    {
      label: 'Help',
      submenu: [{
        label: 'About Mizara ERP',
        click: () => dialog.showMessageBox(mainWindow, {
          type: 'info', title: 'About Mizara ERP',
          message: `Mizara ERP Desktop ${app.getVersion()}`,
          detail: `Server: ${APP_URL}\nElectron ${process.versions.electron}`,
        }),
      }],
    },
  ];
  Menu.setApplicationMenu(Menu.buildFromTemplate(template));
}

// Only one copy of the app: a second launch focuses the open window.
if (!app.requestSingleInstanceLock()) {
  app.quit();
} else {
  app.on('second-instance', () => {
    if (!mainWindow) return;
    if (mainWindow.isMinimized()) mainWindow.restore();
    mainWindow.focus();
  });

  // The Angular dev server (npm start) uses a self-signed certificate: trust it for localhost only.
  if (isLocalDev) app.commandLine.appendSwitch('ignore-certificate-errors');

  app.whenReady().then(() => {
    // Grant only what the ERP needs, and only to the ERP itself.
    const allowed = new Set(['clipboard-sanitized-write', 'clipboard-read', 'fullscreen', 'notifications']);
    session.defaultSession.setPermissionRequestHandler((wc, permission, callback) => {
      callback(allowed.has(permission) && isAppUrl(wc.getURL()));
    });
    registerQbizoIpc();
    buildMenu();
    createWindow();
  });

  app.on('window-all-closed', () => app.quit());
}
