/* The web app is gone. Browsers that used it still have its offline helper, and they come
   back here to look for a newer one: this is it. It clears what the old one kept, takes
   itself out, and reloads any open page so it shows what is really here now. */
self.addEventListener("install", () => self.skipWaiting());
self.addEventListener("activate", e => e.waitUntil((async () => {
  for (const k of await caches.keys()) await caches.delete(k);
  await self.registration.unregister();
  for (const c of await self.clients.matchAll({ type:"window" })) c.navigate(c.url).catch(() => {});
})()));
