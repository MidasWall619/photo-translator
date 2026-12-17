const { contextBridge } = require('electron');
contextBridge.exposeInMainWorld('transitionalsDesktop', { platform: process.platform });
