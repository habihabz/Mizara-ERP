// Preload for the local Qbizo connection window only (never the ERP page).
const { contextBridge, ipcRenderer } = require('electron');
contextBridge.exposeInMainWorld('qbizoSettings', Object.freeze({
  get: () => ipcRenderer.invoke('qbizo:settings:get'),
  test: (c) => ipcRenderer.invoke('qbizo:settings:test', c),
  save: (c) => ipcRenderer.invoke('qbizo:settings:save', c),
  close: () => ipcRenderer.invoke('qbizo:settings:close'),
}));
