// Minimal installability service worker for Flutter Web (network-first, no stale caching).
// Satisfies Android Chrome / Samsung Internet / Edge PWA WebAPK checks without
// trapping users on outdated main.dart.js bundles or icon font subsets.
self.addEventListener('install', function (event) {
  self.skipWaiting();
});

self.addEventListener('activate', function (event) {
  event.waitUntil(self.clients.claim());
});

self.addEventListener('fetch', function (event) {
  var req = event.request;
  if (req.method !== 'GET') return;
  if (!req.url.startsWith(self.location.origin)) return;
  // Let browser handle navigation and asset requests normally over the network.
  return;
});
