// Replace previously installed Flutter workers at their original script URL.
self.addEventListener('install', (event) => {
  event.waitUntil(self.skipWaiting());
});
self.addEventListener('activate', (event) => {
  event.waitUntil((async () => {
    await Promise.allSettled(['flutter-app-cache', 'flutter-temp-cache', 'flutter-app-manifest']
      .map((key) => caches.delete(key)));
    await self.registration.unregister();
  })());
});
