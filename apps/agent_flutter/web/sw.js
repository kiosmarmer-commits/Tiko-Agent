// Tiko Agent — service worker PWA minimal (UI-UX-08).
//
// Strategi:
//  - Aset build statis (dokumen, script, style, ikon): stale-while-revalidate
//    — dilayani dari cache lalu diperbarui di latar agar load cepat.
//  - Permintaan API `/v1/*` dan WebSocket: JANGAN pernah dicache — selalu
//    network-only, karena memuat respons agent/chat lama berbahaya dan
//    sesi berbasis cookie tidak boleh disimpan di cache.
//  - Cross-origin: diteruskan apa adanya (fail-open).
//
// Tanpa dependency; versi cache dinaikkan manual saat aset berubah besar.

const CACHE_NAME = 'tiko-shell-v1';

self.addEventListener('install', (event) => {
  // Tidak ada precache daftar aset manual — aset di-cache saat pertama
  // dipakai (runtime caching) supaya hash nama file build tak perlu
  // di-hardcode di sini.
  self.skipWaiting();
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    (async () => {
      const keys = await caches.keys();
      await Promise.all(
        keys.filter((k) => k !== CACHE_NAME).map((k) => caches.delete(k)),
      );
      await self.clients.claim();
    })(),
  );
});

self.addEventListener('fetch', (event) => {
  const request = event.request;
  if (request.method !== 'GET') return;

  const url = new URL(request.url);
  if (url.origin !== self.location.origin) return;

  // API dan WebSocket selalu network-only (fail-closed terhadap cache).
  if (url.pathname.startsWith('/v1/') || url.pathname === '/v1') return;
  if (url.pathname.startsWith('/ws')) return;

  // Navigasi halaman: network-first agar shell baru segera terpakai,
  // fallback ke cache saat offline.
  if (request.mode === 'navigate') {
    event.respondWith(
      (async () => {
        try {
          const fresh = await fetch(request);
          const cache = await caches.open(CACHE_NAME);
          cache.put(request, fresh.clone());
          return fresh;
        } catch (e) {
          const cached = await caches.match(request);
          if (cached) return cached;
          throw e;
        }
      })(),
    );
    return;
  }

  // Aset statis lain: stale-while-revalidate.
  event.respondWith(
    (async () => {
      const cache = await caches.open(CACHE_NAME);
      const cached = await cache.match(request);
      const network = fetch(request)
        .then((response) => {
          if (response && response.status === 200) {
            cache.put(request, response.clone());
          }
          return response;
        })
        .catch(() => undefined);
      return cached || (await network) || Response.error();
    })(),
  );
});
