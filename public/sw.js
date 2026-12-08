// Eternity service worker.
// Start appky nesmí čekat na síť: stránka i assety jdou hned z cache. API se necachuje nikdy.
// Nová verze se po deployi nainstaluje na pozadí a čeká. Appka ukáže lištu „Nová verze“
// (UpdatePrompt.tsx) a po ťuknutí pošle SKIP_WAITING → přepne se bez restartu.
// Bez ťuknutí se nová verze projeví při dalším spuštění.
// __BUILD_ID__ doplní build (vite.config.ts) → každý deploy = jiný sw.js = prohlížeč pozná update.
const CACHE = "eternity-shell-__BUILD_ID__";
const SHELL = ["/", "/manifest.webmanifest", "/pwa-icon-e-192.png", "/pwa-icon-e-512.png", "/apple-touch-icon-e.png"];

self.addEventListener("install", (event) => {
  // cache: "reload" → shell vždy čerstvě ze sítě, ne z HTTP cache prohlížeče
  event.waitUntil(caches.open(CACHE).then((cache) => cache.addAll(SHELL.map((url) => new Request(url, { cache: "reload" })))));
});

self.addEventListener("message", (event) => {
  if (event.data && event.data.type === "SKIP_WAITING") self.skipWaiting();
});

self.addEventListener("activate", (event) => {
  event.waitUntil(
    caches.keys()
      .then((keys) => Promise.all(keys.filter((key) => key !== CACHE).map((key) => caches.delete(key))))
      .then(() => self.clients.claim()),
  );
});

const put = (request, response) => {
  if (response && response.ok && response.type === "basic") {
    const copy = response.clone();
    caches.open(CACHE).then((cache) => cache.put(request, copy));
  }
  return response;
};

self.addEventListener("fetch", (event) => {
  const { request } = event;
  if (request.method !== "GET") return;
  const url = new URL(request.url);
  if (url.origin !== self.location.origin || url.pathname.startsWith("/api/")) return;

  // hashované assety se nemění → cache first
  if (url.pathname.startsWith("/assets/")) {
    event.respondWith(caches.match(request).then((cached) => cached || fetch(request).then((response) => put(request, response))));
    return;
  }

  // stránka a ostatní soubory → okamžitě z cache, na pozadí aktualizovat
  const key = request.mode === "navigate" ? "/" : request;
  event.respondWith(
    caches.match(key).then((cached) => {
      const network = fetch(request).then((response) => put(key, response)).catch(() => cached);
      if (cached) {
        event.waitUntil(network);
        return cached;
      }
      return network;
    }),
  );
});
