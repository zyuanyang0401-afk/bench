// 讓手機可以把網站「安裝」成 App。不快取任何資料，永遠拿最新版。
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', e => e.waitUntil(self.clients.claim()));
self.addEventListener('fetch', () => {});
