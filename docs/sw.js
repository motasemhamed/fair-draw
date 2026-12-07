/* القرعة العادلة — Service Worker: offline app shell + CDN cache.
   Precaches only same-origin files at install (so install never fails
   when a CDN is unreachable); SheetJS + Google Fonts are cached at
   runtime on first fetch, so the installed app works offline after
   the first load. No user data is ever sent anywhere: the app stores
   data only in the device browser's localStorage. */
var CACHE = 'quraa-adila-v1';
var SHELL = ['./', 'index.html', 'manifest.json',
  'icons/icon-192.png', 'icons/icon-512.png',
  'icons/icon-maskable-512.png', 'icons/icon.svg'];
var CDN_HOSTS = ['cdn.sheetjs.com', 'fonts.googleapis.com', 'fonts.gstatic.com'];

self.addEventListener('install', function (e) {
  e.waitUntil(
    caches.open(CACHE).then(function (c) { return c.addAll(SHELL); })
      .then(function () { return self.skipWaiting(); })
  );
});

self.addEventListener('activate', function (e) {
  e.waitUntil(
    caches.keys().then(function (keys) {
      return Promise.all(keys.filter(function (k) { return k !== CACHE; })
        .map(function (k) { return caches.delete(k); }));
    }).then(function () { return self.clients.claim(); })
  );
});

self.addEventListener('fetch', function (e) {
  if (e.request.method !== 'GET') return;
  var url = new URL(e.request.url);
  var sameOrigin = url.origin === self.location.origin;
  var cdn = CDN_HOSTS.indexOf(url.hostname) !== -1;
  if (!sameOrigin && !cdn) return;
  e.respondWith(
    caches.match(e.request).then(function (hit) {
      if (hit) return hit;
      return fetch(e.request).then(function (res) {
        if (res && (res.ok || res.type === 'opaque')) {
          var copy = res.clone();
          caches.open(CACHE).then(function (c) { c.put(e.request, copy); });
        }
        return res;
      }).catch(function (err) {
        if (e.request.mode === 'navigate') return caches.match('index.html');
        throw err;
      });
    })
  );
});
