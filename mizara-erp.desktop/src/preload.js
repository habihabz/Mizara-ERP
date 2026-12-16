// Runs before the ERP page loads, isolated from it. Exposes a small, fixed API as window.mizaraDesktop:
//  isDesktop / platform — the Angular app branches on these for desktop-only UI (start chooser, Qbizo reports);
//  qbizo — Offline ERP (Qbizo) reports: status(), report(name, params), openSettings(), onChange(cb).
//          Only named reports with typed parameters; the main process answers pages from the ERP origin only.
const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('mizaraDesktop', Object.freeze({
  isDesktop: true,
  platform: process.platform,
  qbizo: Object.freeze({
    status: () => ipcRenderer.invoke('qbizo:status'),
    report: (name, params) => ipcRenderer.invoke('qbizo:report', String(name), params || {}),
    openSettings: () => ipcRenderer.invoke('qbizo:openSettings'),
    onChange: (cb) => { if (typeof cb === 'function') ipcRenderer.on('qbizo:changed', () => cb()); },
  }),
}));
